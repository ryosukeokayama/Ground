import Foundation
import Observation

/// テンポ・拍子・再生状態と、タイムラインの表示設定。タイムラインはすべてこの BPM を基準にする
@MainActor
@Observable
final class TransportState {
    /// テンポのオートメーションがないときの BPM
    var bpm: Double = 120
    /// テンポのオートメーション(値は BPM、拍の順)。点があればこちらが優先される
    var tempoPoints: [AutomationPoint] = []
    static let tempoRange: ClosedRange<Double> = 20...300
    /// 曲の長さ(小節数)。タイムラインはここまで表示する
    var barCount = 128
    static let barCountRange: ClosedRange<Int> = 1...9999

    /// 範囲内に収めて長さを変える
    func setBarCount(_ count: Int) {
        barCount = min(max(count, Self.barCountRange.lowerBound), Self.barCountRange.upperBound)
    }
    var beatsPerBar = 4
    var beatUnit = 4
    /// 再生ヘッドの位置(拍単位、0 始まり)
    var positionInBeats: Double = 0
    private(set) var isPlaying = false
    /// ルーラーで再生ヘッドをドラッグしている間(曲は鳴らさない)
    var isScrubbing = false

    var isCycleEnabled = false
    var cycleStartBeat: Double = 0
    var cycleEndBeat: Double = 16

    var snap: SnapDivision = .smart
    /// 横方向のズーム(1 拍あたりのポイント数)
    var pixelsPerBeat: Double = 13.33
    /// 最大まで拡大すると 1/64 音符が約 25pt になる
    static let pixelsPerBeatRange: ClosedRange<Double> = 4...400
    static let laneHeightRange: ClosedRange<Double> = 24...200

    /// 横ズームをスライダーで均等に操作できるよう対数で扱う
    var horizontalZoomLevel: Double {
        get { log(pixelsPerBeat) }
        set { pixelsPerBeat = min(max(exp(newValue), Self.pixelsPerBeatRange.lowerBound), Self.pixelsPerBeatRange.upperBound) }
    }

    func zoomHorizontally(by factor: Double) {
        horizontalZoomLevel = log(pixelsPerBeat * factor)
    }

    func zoomVertically(by factor: Double) {
        laneHeight = min(max(laneHeight * factor, Self.laneHeightRange.lowerBound), Self.laneHeightRange.upperBound)
    }
    /// 縦方向のズーム(レーンの高さ)
    var laneHeight: Double = 84

    /// 再生の速さ(1 倍以外では曲は鳴らさない)
    var playbackRate: PlaybackRate = .normal

    // MARK: 点滅(Flash)
    /// 点滅の速さのオートメーション(値は FlashRate の段、拍の順)。点がなければ Off
    var flashPoints: [AutomationPoint] = []
    var flashMode: FlashMode = .white
    /// 点滅の強さ 0...1
    var flashStrength: Double = 1

    func flashRate(at beat: Double) -> FlashRate {
        FlashRate(automationValue: flashPoints.value(at: beat) ?? 0)
    }

    /// その拍の点滅の量 0...1。間隔の前半で光り、後半で消える(速いほど細かく点滅する)
    func flashLevel(at beat: Double) -> Double {
        guard let interval = flashRate(at: beat).intervalBeats, beat >= 0 else { return 0 }
        let phase = (beat / interval) - (beat / interval).rounded(.down)
        // 遅い点滅は光ってからすっと消え、速い点滅はオン・オフをはっきりさせる
        let level = interval >= 1 ? exp(-phase * 6) : (phase < 0.5 ? 1 : 0)
        return level * flashStrength
    }

    @ObservationIgnored private var playTask: Task<Void, Never>?

    func togglePlay() {
        if isPlaying { stop() } else { play() }
    }

    func play() {
        guard !isPlaying else { return }
        isPlaying = true
        playTask = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                self?.advance(seconds: (now - last).inSeconds)
                last = now
            }
        }
    }

    /// 再生中なら止める。止まっているときに押すと先頭(サイクル中はサイクルの始点)に戻る
    func stop() {
        if isPlaying {
            isPlaying = false
            playTask?.cancel()
            playTask = nil
        } else {
            positionInBeats = isCycleEnabled ? cycleStartBeat : 0
        }
    }

    func returnToStart() {
        positionInBeats = 0
    }

    func snapped(_ beats: Double) -> Double {
        let step = snapBeats
        return max(0, (beats / step).rounded(.down) * step)
    }

    /// スナップ単位で最も近い位置に丸める(リージョンの移動・伸縮用)
    func roundedToSnap(_ beats: Double) -> Double {
        let step = snapBeats
        return (beats / step).rounded() * step
    }

    /// スナップの間隔(拍単位)。Smart のときは画面に見えている目盛りの細かさに合わせる
    var snapBeats: Double {
        guard snap == .smart else { return snap.beats(beatsPerBar: beatsPerBar) }
        let steps = [1.0 / 16, 1.0 / 8, 1.0 / 4, 1.0 / 2, 1]
        return steps.first { $0 * pixelsPerBeat >= Self.smartSnapMinimumWidth } ?? Double(beatsPerBar)
    }

    /// Smart スナップで選ぶ間隔の最小の幅(タイムラインの細かい目盛りと同じ)
    static let smartSnapMinimumWidth = 10.0

    // MARK: - テンポ

    /// その拍での BPM
    func tempo(at beat: Double) -> Double {
        let value = tempoPoints.value(at: beat) ?? bpm
        return min(max(value, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
    }

    /// 再生ヘッド位置の BPM。編集すると、オートメーションがあればその位置を決めている点の値を変える
    var currentTempo: Double {
        get { tempo(at: positionInBeats) }
        set {
            let value = min(max(newValue, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
            guard !tempoPoints.isEmpty else { bpm = value; return }
            let index = tempoPoints.lastIndex { $0.beat <= positionInBeats } ?? 0
            tempoPoints[index].value = value
        }
    }

    /// 曲の頭からその拍までの秒数。テンポの変化を積分して求める
    func seconds(atBeat beat: Double) -> Double {
        guard beat > 0 else { return 0 }
        let points = tempoPoints
        guard let first = points.first else { return beat * 60 / tempo(at: 0) }

        var total = 0.0
        // 最初の点より前は最初の値のまま
        total += Self.constantSeconds(from: 0, to: min(beat, max(0, first.beat)), bpm: tempo(at: 0))
        for (a, b) in zip(points, points.dropFirst()) where a.beat < beat {
            let end = min(beat, b.beat)
            guard end > a.beat else { continue }
            let v0 = clampTempo(a.value), v1 = clampTempo(b.value)
            let length = b.beat - a.beat
            switch a.curve {
            case .step:
                total += Self.constantSeconds(from: a.beat, to: end, bpm: v0)
            case .linear where abs(v1 - v0) > 1e-9:
                let vEnd = v0 + (v1 - v0) * (end - a.beat) / length
                total += 60 * length / (v1 - v0) * log(vEnd / v0)
            case .linear:
                total += Self.constantSeconds(from: a.beat, to: end, bpm: v0)
            case .smooth:
                // なめらかな変化は細かく区切って足す
                let steps = 32
                let h = (end - a.beat) / Double(steps)
                for i in 0..<steps {
                    let mid = a.beat + (Double(i) + 0.5) * h
                    total += h * 60 / clampTempo(a.curve.interpolate(v0, v1, (mid - a.beat) / length))
                }
            }
        }
        if let last = points.last, beat > last.beat {
            total += Self.constantSeconds(from: max(0, last.beat), to: beat, bpm: clampTempo(last.value))
        }
        return total
    }

    /// 曲の頭から seconds 秒の位置の拍(テンポの変化を含めて、秒数の計算を逆にたどる)
    func beat(atSeconds seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        var low = 0.0
        var high = max(1, seconds * Self.tempoRange.upperBound / 60)
        for _ in 0..<60 {
            let mid = (low + high) / 2
            if self.seconds(atBeat: mid) < seconds { low = mid } else { high = mid }
        }
        return high
    }

    /// 長さを、seconds 秒(曲の終わり)を含む小節まで + 1 小節の余白にする
    func fitLength(toSeconds seconds: Double) {
        guard seconds > 0 else { return }
        let bars = Int((beat(atSeconds: seconds) / Double(beatsPerBar)).rounded(.up))
        setBarCount(bars + 1)
    }

    private func clampTempo(_ value: Double) -> Double {
        min(max(value, Self.tempoRange.lowerBound), Self.tempoRange.upperBound)
    }

    private static func constantSeconds(from a: Double, to b: Double, bpm: Double) -> Double {
        b > a ? (b - a) * 60 / bpm : 0
    }

    private func advance(seconds: Double) {
        let bpm = tempo(at: positionInBeats)
        guard bpm > 0 else { return }
        var next = positionInBeats + seconds * playbackRate.factor * bpm / 60
        // サイクルの終わりをまたいだときだけ頭に戻る(終わりより後から再生したときはそのまま進む)
        if isCycleEnabled, cycleEndBeat > cycleStartBeat, positionInBeats < cycleEndBeat, next >= cycleEndBeat {
            next = cycleStartBeat + (next - cycleEndBeat).truncatingRemainder(dividingBy: cycleEndBeat - cycleStartBeat)
        }
        positionInBeats = next
    }

    // MARK: - 表示用

    /// 小節.拍.16分.ティック(1/16 = 240 ティック)
    var positionText: String {
        let beatIndex = Int(positionInBeats)
        let bar = beatIndex / beatsPerBar + 1
        let beat = beatIndex % beatsPerBar + 1
        let sixteenths = (positionInBeats - Double(beatIndex)) * 4
        let division = Int(sixteenths)
        let tick = Int((sixteenths - Double(division)) * 240)
        return "\(bar).\(beat).\(division + 1)." + String(format: "%03d", tick)
    }

    /// 分:秒.ミリ秒(テンポの変化も含めた経過時間)
    var timeText: String {
        let seconds = seconds(atBeat: positionInBeats)
        let minutes = Int(seconds) / 60
        return String(format: "%d:%06.3f", minutes, seconds - Double(minutes * 60))
    }
}

/// 再生の速さ(細かい動きを確かめるときに遅くできる)
enum PlaybackRate: String, CaseIterable, Identifiable {
    case normal = "1×"
    case half = "1/2×"
    case quarter = "1/4×"

    var id: Self { self }

    var factor: Double {
        switch self {
        case .normal: 1
        case .half: 0.5
        case .quarter: 0.25
        }
    }
}

enum SnapDivision: String, CaseIterable, Identifiable {
    /// 拡大率に合わせて自動で変わる(Logic Pro の Smart と同じ考え方)
    case smart = "Smart"
    case bar = "Bar"
    case half = "1/2"
    case quarter = "1/4"
    case eighth = "1/8"
    case sixteenth = "1/16"
    case thirtySecond = "1/32"
    case sixtyFourth = "1/64"

    var id: Self { self }

    func beats(beatsPerBar: Int) -> Double {
        switch self {
        case .smart, .bar: Double(beatsPerBar)
        case .half: 2
        case .quarter: 1
        case .eighth: 0.5
        case .sixteenth: 0.25
        case .thirtySecond: 0.125
        case .sixtyFourth: 0.0625
        }
    }
}

private extension Duration {
    var inSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}
