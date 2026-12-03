import Foundation

/// グラデーションの色 1 つ。position は 0...1
struct ColorStop: Hashable, Codable, Identifiable {
    var id = UUID()
    var hex: String
    var position: Double

    init(hex: String, position: Double) {
        self.hex = hex
        self.position = position
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        hex = try container.decode(String.self, forKey: .hex)
        position = try container.decode(Double.self, forKey: .position)
    }
}

/// 色の組み合わせのプリセット(最大 6 色)。先頭の 6 つは Tidy TL と同じ
enum GroundPalette: String, Codable, CaseIterable, Identifiable {
    case tide, sunset, ocean, neon, ember, mono
    case vapor, acid, ice, forest, gold, rave
    case midnight, candy, toxic, lava, aurora, sakura
    case chrome, infrared

    var id: Self { self }
    var title: String { rawValue.capitalized }

    static let maxColors = 6

    var stops: [ColorStop] {
        let colors: [(String, Double)] = switch self {
        case .tide: [("#5FB39A", 0.0), ("#F2873A", 0.48), ("#E8402F", 0.7), ("#3B1E73", 1.0)]
        case .sunset: [("#1A0B3D", 0.0), ("#C2185B", 0.35), ("#FF7A2F", 0.7), ("#FFD9A0", 1.0)]
        case .ocean: [("#050A30", 0.0), ("#2E5BFF", 0.45), ("#7FA7FF", 0.75), ("#F4D2F0", 1.0)]
        case .neon: [("#0D0221", 0.0), ("#FF00A0", 0.4), ("#00F0FF", 0.75), ("#FFFFFF", 1.0)]
        case .ember: [("#000000", 0.0), ("#7A0A0A", 0.35), ("#FF3B00", 0.7), ("#FFB36B", 1.0)]
        case .mono: [("#000000", 0.0), ("#FFFFFF", 1.0)]
        case .vapor: [("#120024", 0.0), ("#5B1AA8", 0.3), ("#FF4FD8", 0.6), ("#5CE1FF", 0.85), ("#FFF2A8", 1.0)]
        case .acid: [("#000000", 0.0), ("#1B3D00", 0.3), ("#7CFF00", 0.65), ("#F4FF7A", 1.0)]
        case .ice: [("#02060F", 0.0), ("#0B2A4A", 0.3), ("#3FA9F5", 0.65), ("#D9F4FF", 0.9), ("#FFFFFF", 1.0)]
        case .forest: [("#020D06", 0.0), ("#0E3B23", 0.35), ("#3FA34D", 0.7), ("#D7F29B", 1.0)]
        case .gold: [("#0A0602", 0.0), ("#4A2A05", 0.35), ("#C98A1B", 0.7), ("#FFE7A3", 1.0)]
        case .rave: [("#FF0055", 0.0), ("#FFB800", 0.2), ("#00FF85", 0.4), ("#00B3FF", 0.6), ("#8A00FF", 0.8), ("#FF0055", 1.0)]
        case .midnight: [("#000000", 0.0), ("#060B26", 0.4), ("#1C2A6B", 0.75), ("#6E7BD9", 1.0)]
        case .candy: [("#FF9ACB", 0.0), ("#FFD1E8", 0.3), ("#B8F2FF", 0.65), ("#C7B8FF", 1.0)]
        case .toxic: [("#030300", 0.0), ("#2E0854", 0.35), ("#B5FF00", 0.7), ("#00FFC8", 1.0)]
        case .lava: [("#050000", 0.0), ("#3A0000", 0.25), ("#C41E00", 0.55), ("#FF8C00", 0.8), ("#FFF5B0", 1.0)]
        case .aurora: [("#00040A", 0.0), ("#003B3A", 0.3), ("#00E58A", 0.6), ("#6C4CFF", 0.85), ("#FF5CC8", 1.0)]
        case .sakura: [("#1B0B12", 0.0), ("#7A2848", 0.35), ("#F7A1C4", 0.7), ("#FFF0F5", 1.0)]
        case .chrome: [("#050505", 0.0), ("#3A3F47", 0.3), ("#C9D1D9", 0.55), ("#2B2F36", 0.75), ("#FFFFFF", 1.0)]
        case .infrared: [("#000000", 0.0), ("#2A0033", 0.25), ("#C2005A", 0.5), ("#FF5A00", 0.75), ("#FFFF66", 1.0)]
        }
        return colors.map { ColorStop(hex: $0.0, position: $0.1) }
    }
}
