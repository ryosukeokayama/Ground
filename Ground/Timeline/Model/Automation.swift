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

/// オートメーションの線(テンポと、映像レーンの明るさ)
enum AutomationTarget: Hashable {
    case tempo
    /// 映像レーンの明るさ
    case brightness(Lane.ID)

    var isTempo: Bool { self == .tempo }
}
