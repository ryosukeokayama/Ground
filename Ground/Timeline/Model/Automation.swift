import Foundation

/// オートメーションの点から次の点までのつなぎ方
enum AutomationCurve: String, CaseIterable, Codable, Identifiable {
    case linear
    case smooth
    case step

    var id: Self { self }

    var title: String {
        switch self {
        case .linear: "Linear"
        case .smooth: "Smooth"
        case .step: "Step"
        }
    }

    var systemImage: String {
        switch self {
        case .linear: "line.diagonal"
        case .smooth: "point.topleft.down.to.point.bottomright.curvepath"
        case .step: "stairs"
        }
    }

    /// 区間の中の位置 t(0...1)での a から b への値
    func interpolate(_ a: Double, _ b: Double, _ t: Double) -> Double {
        switch self {
        case .linear: a + (b - a) * t
        case .smooth: a + (b - a) * t * t * (3 - 2 * t)
        case .step: a
        }
    }
}

/// オートメーションの点。curve はこの点から次の点までのつなぎ方
struct AutomationPoint: Identifiable, Hashable, Codable {
    var id = UUID()
    var beat: Double
    var value: Double
    var curve: AutomationCurve = .linear
}

extension Array where Element == AutomationPoint {
    /// 拍の順に並べたもの
    var sortedByBeat: [AutomationPoint] { sorted { $0.beat < $1.beat } }

    /// その拍での値。点がなければ nil。最初の点より前は最初の値、最後の点より後は最後の値が続く
    /// (配列は拍の順に並んでいる前提)
    func value(at beat: Double) -> Double? {
        guard let first, let last else { return nil }
        if beat <= first.beat { return first.value }
        if beat >= last.beat { return last.value }
        // 二分探索で beat を含む区間を探す
        var low = 0, high = count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if self[mid].beat <= beat { low = mid } else { high = mid }
        }
        let a = self[low], b = self[high]
        let length = b.beat - a.beat
        return a.curve.interpolate(a.value, b.value, length > 0 ? (beat - a.beat) / length : 1)
    }
}

/// 点滅(Flash)の速さ。オートメーションの値は段の番号(0 = Off、上へ行くほど速い)
enum FlashRate: Int, CaseIterable, Identifiable {
    case off = 0
    case whole, half, quarter, eighth, sixteenth, thirtySecond, sixtyFourth

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Off"
        case .whole: "1/1"
        case .half: "1/2"
        case .quarter: "1/4"
        case .eighth: "1/8"
        case .sixteenth: "1/16"
        case .thirtySecond: "1/32"
        case .sixtyFourth: "1/64"
        }
    }

    /// 1 回の点滅の間隔(拍。4 分音符 = 1 拍)。Off は nil
    var intervalBeats: Double? {
        switch self {
        case .off: nil
        case .whole: 4
        case .half: 2
        case .quarter: 1
        case .eighth: 0.5
        case .sixteenth: 0.25
        case .thirtySecond: 0.125
        case .sixtyFourth: 0.0625
        }
    }

    static let range: ClosedRange<Double> = 0...Double(allCases.count - 1)

    /// オートメーションの値(途中の値は下の段に丸める)から
    init(automationValue value: Double) {
        let index = Int(min(max(value, Self.range.lowerBound), Self.range.upperBound).rounded(.down))
        self = FlashRate(rawValue: index) ?? .off
    }
}

/// 点滅の仕方
enum FlashMode: String, CaseIterable, Identifiable, Codable {
    /// 白く光らせる
    case white
    /// 黒く消す(ブラックアウト)
    case black

    var id: Self { self }
    var title: String {
        switch self {
        case .white: "White"
        case .black: "Blackout"
        }
    }
}

/// オートメーションの線(テンポ、または点滅)
enum AutomationTarget: Hashable {
    case tempo
    case flash

    var isTempo: Bool { self == .tempo }
}
