import Foundation

/// 設定値 1 つ。React To を選ぶと、Quiet〜Loud の間を音(またはビート)に合わせて動く。
/// Tidy TL の VisualParameter と同じ形で、反応元にビート(Beat / Bar)を足している
struct GroundParameter: Hashable, Codable {
    /// 0...1(項目ごとの実際の範囲へはシェーダーで変換する)
    var value: Double
    var reaction = ParameterReaction()

    init(value: Double, reaction: ParameterReaction = ParameterReaction()) {
        self.value = value
        self.reaction = reaction
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = try container.decodeIfPresent(Double.self, forKey: .value) ?? 0.5
        reaction = try container.decodeIfPresent(ParameterReaction.self, forKey: .reaction) ?? ParameterReaction()
    }

    /// 音に反応させた値を作る(プリセット用)
    static func reacting(_ source: AudioBand, from minimum: Double, to maximum: Double, sensitivity: Double = 0.5) -> GroundParameter {
        GroundParameter(value: minimum, reaction: ParameterReaction(source: source, sensitivity: sensitivity, minimum: minimum, maximum: maximum))
    }

    /// 音の大きさから、今の値 0...1 を求める
    func resolved(levels: ReactionLevels) -> Double {
        guard reaction.source != .off else { return value }
        let level = levels[reaction.source]
        // Sensitivity 50% で音の大きさそのまま、100% で半分の音でも振り切る
        let response = min(max(level * reaction.sensitivity * 2, 0), 1)
        return reaction.minimum + (reaction.maximum - reaction.minimum) * response
    }
}

/// 設定値を音に合わせる設定(React to / Sensitivity / Value range)
struct ParameterReaction: Hashable, Codable {
    var source: AudioBand = .off
    /// 0...1
    var sensitivity = 0.5
    /// 音がないときと、いちばん大きいときの値(0...1)
    var minimum = 0.0
    var maximum = 1.0
}

/// 反応のもと
enum AudioBand: String, Codable, CaseIterable, Identifiable {
    case off
    /// 全体の音量
    case level
    /// 低音(キック・ベース)
    case bass
    /// 中音(ボーカル・スネア)
    case mid
    /// 高音(ハイハット・シンバル)
    case high
    /// 拍の頭で 1 になり、次の拍までに 0 へ落ちる(BPM から求めるので、曲がなくても動く)
    case beat
    /// 小節の頭で 1 になり、小節の終わりまでに 0 へ落ちる
    case bar
    /// 小節の間に 0 から 1 へ一定の速さで上がる(回転などをテンポに合わせる)
    case barRamp

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Off"
        case .level: "Level"
        case .bass: "Bass"
        case .mid: "Mid"
        case .high: "High"
        case .beat: "Beat"
        case .bar: "Bar"
        case .barRamp: "Bar Ramp"
        }
    }
}

/// その時刻の反応のもとの値(0...1)
struct ReactionLevels {
    var values: [AudioBand: Double] = [:]

    subscript(band: AudioBand) -> Double {
        values[band] ?? 0
    }

    static let silent = ReactionLevels()
}

/// 設定項目の説明
struct ParameterSpec: Hashable, Identifiable {
    var key: String
    var title: String
    var defaultValue: Double
    var id: String { key }

    init(_ key: String, _ title: String, _ defaultValue: Double) {
        self.key = key
        self.title = title
        self.defaultValue = defaultValue
    }
}

/// 設定値を名前で持つ入れ物(Codable のまま保存できる)
typealias ParameterValues = [String: GroundParameter]

extension Dictionary where Key == String, Value == GroundParameter {
    func value(_ spec: ParameterSpec) -> GroundParameter {
        self[spec.key] ?? GroundParameter(value: spec.defaultValue)
    }
}
