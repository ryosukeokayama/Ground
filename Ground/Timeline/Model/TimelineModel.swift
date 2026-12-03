import Foundation

/// タイムラインの 1 トラック(映像・エフェクト・歌詞)。Tidy TL の Track と同じ形で、灯体の代わりに種類を持つ
struct Track: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var isExpanded = true
    var lanes: [Lane]

    var kind: LaneKind { lanes.first?.kind ?? .visual }
    var isVisual: Bool { kind == .visual }
}

extension Track {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        isExpanded = try container.decodeIfPresent(Bool.self, forKey: .isExpanded) ?? true
        lanes = try container.decodeIfPresent([Lane].self, forKey: .lanes) ?? []
    }
}

/// トラックの中のレーン
struct Lane: Identifiable, Hashable, Codable {
    var id = UUID()
    var kind: LaneKind
    var regions: [Region] = []
    /// 明るさのオートメーション(映像レーンだけ。値は 0...2 の倍率、1 = 100%)。点がなければ 100%
    var automation: [AutomationPoint] = []

    static let brightnessRange: ClosedRange<Double> = 0...2

    /// その拍の明るさの倍率
    func brightness(at beat: Double) -> Double {
        automation.value(at: beat) ?? 1
    }
}

extension Lane {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(LaneKind.self, forKey: .kind)
        regions = try container.decodeIfPresent([Region].self, forKey: .regions) ?? []
        automation = try container.decodeIfPresent([AutomationPoint].self, forKey: .automation) ?? []
    }
}

enum LaneKind: String, CaseIterable, Codable {
    /// 映像(レイヤー + エフェクト + 仕上げ)
    case visual
    /// 画面全体にかけるエフェクト(点滅・分割・色相反転・ガラス・歪み)
    case effect
    /// 歌詞の文字
    case text

    var title: String {
        switch self {
        case .visual: "Visual"
        case .effect: "Effects"
        case .text: "Lyrics"
        }
    }

    var systemImage: String {
        switch self {
        case .visual: "sparkles.tv"
        case .effect: "bolt.fill"
        case .text: "textformat"
        }
    }
}

/// レーン上に置く「この時間はこの状態」のまとまり(Tidy TL と同じ)
struct Region: Identifiable, Hashable, Codable {
    var id = UUID()
    var startBeat: Double
    var lengthBeats: Double
    var fadeInBeats: Double = 0
    var fadeOutBeats: Double = 0
    var value: RegionValue
    /// 置いた順番。重なったときは大きい方(後から置いた方)が手前になる
    var serial: Int

    var endBeat: Double { startBeat + lengthBeats }

    func contains(beat: Double) -> Bool {
        beat >= startBeat && beat < endBeat
    }

    /// フェードを含めたその拍での濃さ 0...1
    func weight(at beat: Double) -> Double {
        var weight = 1.0
        if fadeInBeats > 0 { weight = min(weight, (beat - startBeat) / fadeInBeats) }
        if fadeOutBeats > 0 { weight = min(weight, (endBeat - beat) / fadeOutBeats) }
        return min(max(weight, 0), 1)
    }
}

extension Region {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startBeat = try container.decode(Double.self, forKey: .startBeat)
        lengthBeats = try container.decode(Double.self, forKey: .lengthBeats)
        fadeInBeats = try container.decodeIfPresent(Double.self, forKey: .fadeInBeats) ?? 0
        fadeOutBeats = try container.decodeIfPresent(Double.self, forKey: .fadeOutBeats) ?? 0
        value = try container.decode(RegionValue.self, forKey: .value)
        serial = try container.decode(Int.self, forKey: .serial)
    }
}

enum RegionValue: Hashable, Codable {
    /// 映像トラックに置く映像
    case visual(GroundPatch)
    /// エフェクトトラックに置くエフェクト
    case effect(ScreenEffect)
    /// 歌詞トラックに置く文字
    case text(LyricText)

    static func defaultValue(for kind: LaneKind) -> RegionValue {
        switch kind {
        case .visual: .visual(GroundPatch())
        case .effect: .effect(ScreenEffect())
        case .text: .text(LyricText())
        }
    }

    var label: String {
        switch self {
        case .visual(let patch): patch.label
        case .effect(let effect): effect.label
        case .text(let text): text.text.isEmpty ? "Text" : text.text.replacingOccurrences(of: "\n", with: " / ")
        }
    }
}

/// リージョン編集画面から値を読み書きするためのプロパティ
extension Region {
    /// 映像の設定。映像でないリージョンでは nil
    var visualPatch: GroundPatch? {
        get { if case .visual(let patch) = value { patch } else { nil } }
        set { if let newValue { value = .visual(newValue) } }
    }

    /// エフェクトの設定。エフェクトでないリージョンでは nil
    var screenEffect: ScreenEffect? {
        get { if case .effect(let effect) = value { effect } else { nil } }
        set { if let newValue { value = .effect(newValue) } }
    }

    /// 文字の設定。文字でないリージョンでは nil
    var lyricText: LyricText? {
        get { if case .text(let text) = value { text } else { nil } }
        set { if let newValue { value = .text(newValue) } }
    }

    var editableLength: Double {
        get { lengthBeats }
        set {
            lengthBeats = max(0.0625, newValue)  // 1/64 拍まで
            fadeInBeats = min(fadeInBeats, lengthBeats)
            fadeOutBeats = min(fadeOutBeats, lengthBeats - fadeInBeats)
        }
    }

    var editableFadeIn: Double {
        get { fadeInBeats }
        set { fadeInBeats = min(max(0, newValue), lengthBeats - fadeOutBeats) }
    }

    var editableFadeOut: Double {
        get { fadeOutBeats }
        set { fadeOutBeats = min(max(0, newValue), lengthBeats - fadeInBeats) }
    }
}

/// タイムラインに表示する行(Tidy TL のトラス列はないので、トラックだけ)
enum TimelineRow: Identifiable {
    case track(Track, isNested: Bool)

    var id: UUID {
        switch self {
        case .track(let track, _): track.id
        }
    }
}
