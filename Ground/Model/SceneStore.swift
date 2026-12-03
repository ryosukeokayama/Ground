import Foundation
import Observation

/// タイムライン(テンポとシーンの並び)。1 プロジェクトに 1 つ
@MainActor
@Observable
final class SceneStore {
    var bpm: Double = 128
    var beatsPerBar = 4
    /// 曲の何秒目を 1 拍目にするか
    var downbeatSeconds: Double = 0
    var clips: [SceneClip] = []
    var selectedClipID: SceneClip.ID?
    /// 何も読み込んでいないときのタイムラインの長さ(小節)
    var barCount = 64
    /// 書き換えたら増える(保存確認用)
    private(set) var changeCount = 0

    // MARK: - 時間

    func beat(atSeconds seconds: Double) -> Double {
        (seconds - downbeatSeconds) * bpm / 60
    }

    func seconds(atBeat beat: Double) -> Double {
        beat * 60 / max(bpm, 1) + downbeatSeconds
    }

    /// タイムラインの長さ(拍)。曲・最後のシーン・既定の小節数のいちばん長いもの
    func totalBeats(songDuration: Double) -> Double {
        let song = songDuration > 0 ? beat(atSeconds: songDuration) : 0
        let lastClip = clips.map(\.endBeat).max() ?? 0
        let minimum = Double(barCount * beatsPerBar)
        return max(song, lastClip, songDuration > 0 ? 0 : minimum, Double(beatsPerBar * 4))
    }

    // MARK: - シーンの編集

    var selectedClip: SceneClip? {
        clips.first { $0.id == selectedClipID }
    }

    func clip(_ id: SceneClip.ID) -> SceneClip? {
        clips.first { $0.id == id }
    }

    func updateClip(_ id: SceneClip.ID, _ change: (inout SceneClip) -> Void) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        change(&clips[index])
        changeCount += 1
    }

    /// 選んでいるシーンの映像を書き換えるための Binding の元
    var selectedPatch: GroundPatch? {
        get { selectedClip?.patch }
        set {
            guard let id = selectedClipID, let newValue else { return }
            updateClip(id) { $0.patch = newValue }
        }
    }

    /// プリセットからシーンを足す。置ける場所は beat から後ろの最初の空き
    @discardableResult
    func addClip(preset: ScenePreset, atBeat beat: Double, lengthBeats: Double? = nil) -> SceneClip {
        let length = lengthBeats ?? Double(beatsPerBar * 8)
        let start = (beat / Double(beatsPerBar)).rounded(.down) * Double(beatsPerBar)
        var clip = SceneClip(name: preset.name, startBeat: max(0, start), lengthBeats: length, patch: preset.patch)
        // 重なる後ろのシーンがあれば、その手前までにする
        if let next = clips.filter({ $0.startBeat > clip.startBeat }).map(\.startBeat).min() {
            clip.lengthBeats = min(clip.lengthBeats, next - clip.startBeat)
        }
        // 置いた場所に別のシーンがあれば、その後ろへずらす
        if let covering = clips.first(where: { $0.startBeat <= clip.startBeat && $0.endBeat > clip.startBeat }) {
            clip.startBeat = covering.endBeat
            clip.lengthBeats = length
            if let next = clips.filter({ $0.startBeat >= clip.startBeat }).map(\.startBeat).min() {
                clip.lengthBeats = max(Double(beatsPerBar), min(length, next - clip.startBeat))
            }
        }
        clips.append(clip)
        clips.sort { $0.startBeat < $1.startBeat }
        selectedClipID = clip.id
        changeCount += 1
        return clip
    }

    func applyPreset(_ preset: ScenePreset, to id: SceneClip.ID) {
        updateClip(id) {
            $0.patch = preset.patch
            $0.name = preset.name
        }
    }

    func duplicateClip(_ id: SceneClip.ID) {
        guard let original = clip(id) else { return }
        var copy = original
        copy.id = UUID()
        copy.startBeat = original.endBeat
        clips.append(copy)
        clips.sort { $0.startBeat < $1.startBeat }
        selectedClipID = copy.id
        changeCount += 1
    }

    func deleteClip(_ id: SceneClip.ID) {
        clips.removeAll { $0.id == id }
        if selectedClipID == id { selectedClipID = nil }
        changeCount += 1
    }

    /// ドラッグで動かしたあと、拍の順に並べ直す
    func sortClips() {
        clips.sort { $0.startBeat < $1.startBeat }
    }

    func markChanged() {
        changeCount += 1
    }

    // MARK: - 描く内容

    /// 反応のもとの値(曲の帯域 + BPM から作る拍)
    func levels(atSeconds seconds: Double, audio: AudioTrack) -> ReactionLevels {
        let beat = self.beat(atSeconds: seconds)
        let phase = beat - beat.rounded(.down)
        let barLength = Double(max(beatsPerBar, 1))
        let barPosition = beat / barLength
        let barPhase = barPosition - barPosition.rounded(.down)
        var values: [AudioBand: Double] = [
            .beat: beat >= 0 ? exp(-phase * 5) : 0,
            .bar: beat >= 0 ? exp(-barPhase * 4) : 0,
            .barRamp: beat >= 0 ? barPhase : 0,
        ]
        for band in [AudioBand.level, .bass, .mid, .high] {
            values[band] = audio.bandValue(band, atSeconds: seconds)
        }
        return ReactionLevels(values: values)
    }

    /// その時刻のコマ。シーンの切り替え中(Fade In の間)は前のシーンと重ねる
    func frame(atSeconds seconds: Double, audio: AudioTrack, samples: Int) -> GroundFrame {
        let beat = self.beat(atSeconds: seconds)
        let levels = self.levels(atSeconds: seconds, audio: audio)
        let active = clips.filter { $0.startBeat <= beat && beat < $0.endBeat }
        guard let current = active.max(by: { $0.startBeat < $1.startBeat }) else { return .black }

        var weight = 1.0
        var scenes: [[Float]] = []
        // Fade In: 直前に終わったシーン(重なっていればそれ)から切り替える
        if current.fadeInBeats > 0, beat < current.startBeat + current.fadeInBeats {
            let k = (beat - current.startBeat) / current.fadeInBeats
            weight = k * k * (3 - 2 * k)
            let previous = active.filter { $0.id != current.id }.max(by: { $0.startBeat < $1.startBeat })
                ?? clips.filter { $0.endBeat <= current.startBeat + 0.001 && $0.endBeat > current.startBeat - 0.001 }.first
            if let previous {
                scenes.append(GroundEvaluator.sceneValues(for: previous.patch, seconds: seconds, beat: beat,
                                                          weight: 1 - weight, samples: samples, levels: levels))
            }
        }
        // Fade Out: すぐ後に次のシーンがないときだけ、黒へ消す
        if current.fadeOutBeats > 0, beat > current.endBeat - current.fadeOutBeats {
            let hasNext = clips.contains { $0.id != current.id && abs($0.startBeat - current.endBeat) < 0.001 }
            if !hasNext {
                weight *= max(0, (current.endBeat - beat) / current.fadeOutBeats)
            }
        }
        scenes.append(GroundEvaluator.sceneValues(for: current.patch, seconds: seconds, beat: beat,
                                                  weight: weight, samples: samples, levels: levels))
        return GroundFrame(scenes: scenes, post: GroundEvaluator.postValues(for: current.patch, levels: levels))
    }

    // MARK: - 新規

    func reset() {
        bpm = 128
        beatsPerBar = 4
        downbeatSeconds = 0
        clips = []
        selectedClipID = nil
        barCount = 64
        changeCount = 0
    }

    func resetChangeCount() {
        changeCount = 0
    }
}
