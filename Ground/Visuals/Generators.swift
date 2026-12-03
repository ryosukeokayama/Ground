import Foundation

/// 主体になる模様。先頭の 4 つは Tidy TL の映像トラックと同じ模様(設定の意味も同じ)
enum GroundGenerator: String, Codable, CaseIterable, Identifiable {
    /// 色がゆっくり流れて混ざるグラデーション
    case gradients
    /// 中心から広がる輪
    case rings
    /// 縦に揺れる帯
    case waves
    /// 光の玉(夕日のような丸いグラデーション)
    case orb
    /// サイン波を重ねたプラズマ
    case plasma
    /// 奥へ進むトンネル
    case tunnel
    /// 地平線へ続くグリッドと太陽(レトロ)
    case horizon
    /// オーロラのカーテン
    case aurora
    /// 細胞のようなボロノイ
    case cells
    /// 奥から飛んでくる星(ワープ)
    case starfield
    /// くっついたり離れたりする光の玉(ラバランプ)
    case metaballs
    /// 斜めに流れるストライプ
    case bars
    /// 液体・大理石のような模様
    case marble
    /// 渦巻き
    case spiral
    /// 六角形のタイル
    case hexagons
    /// 中心から放射する光線
    case sunburst
    /// 絵の具を水に流したような、つやのある流動体のグラデーション
    case fluid

    var id: Self { self }

    var title: String {
        switch self {
        case .gradients: "Gradients"
        case .rings: "Rings"
        case .waves: "Waves"
        case .orb: "Orb"
        case .plasma: "Plasma"
        case .tunnel: "Tunnel"
        case .horizon: "Horizon Grid"
        case .aurora: "Aurora"
        case .cells: "Cells"
        case .starfield: "Starfield"
        case .metaballs: "Lava"
        case .bars: "Bars"
        case .marble: "Liquid"
        case .spiral: "Spiral"
        case .hexagons: "Hexagons"
        case .sunburst: "Sunburst"
        case .fluid: "Fluid"
        }
    }

    var systemImage: String {
        switch self {
        case .gradients: "circle.lefthalf.filled"
        case .rings: "circle.circle"
        case .waves: "water.waves"
        case .orb: "sun.horizon"
        case .plasma: "flame"
        case .tunnel: "circle.dashed"
        case .horizon: "square.grid.3x3"
        case .aurora: "sparkles"
        case .cells: "circle.hexagongrid"
        case .starfield: "star"
        case .metaballs: "drop"
        case .bars: "line.3.horizontal"
        case .marble: "drop.halffull"
        case .spiral: "tornado"
        case .hexagons: "hexagon"
        case .sunburst: "sun.max"
        case .fluid: "drop.fill"
        }
    }

    /// シェーダーに渡す番号
    var shaderIndex: Float {
        Float(Self.allCases.firstIndex(of: self) ?? 0)
    }

    /// 設定項目(最大 6 つ。シェーダーへは並び順に渡す)
    var specs: [ParameterSpec] {
        switch self {
        case .gradients: [
            .init("scale", "Scale", 0.4),
            .init("speed", "Speed", 0.3),
            .init("warp", "Warp", 0.5),
            .init("offset", "Color Shift", 0),
            .init("detail", "Detail", 0.4),
        ]
        case .rings: [
            .init("count", "Size", 0.5),
            .init("speed", "Speed", 0.3),
            .init("center", "Center", 0.4),
            .init("softness", "Softness", 0.5),
        ]
        case .waves: [
            .init("count", "Frequency", 0.4),
            .init("amplitude", "Amplitude", 0.5),
            .init("speed", "Speed", 0.3),
            .init("width", "Width", 0.5),
        ]
        case .orb: [
            .init("size", "Size", 0.6),
            .init("height", "Height", 0.7),
            .init("softness", "Softness", 0.5),
            .init("speed", "Speed", 0.2),
        ]
        case .plasma: [
            .init("scale", "Scale", 0.4),
            .init("speed", "Speed", 0.3),
            .init("complexity", "Complexity", 0.5),
            .init("offset", "Color Shift", 0),
        ]
        case .tunnel: [
            .init("speed", "Speed", 0.4),
            .init("segments", "Segments", 0.4),
            .init("density", "Density", 0.4),
            .init("square", "Square", 0),
            .init("fog", "Fog", 0.5),
        ]
        case .horizon: [
            .init("speed", "Speed", 0.4),
            .init("horizon", "Horizon", 0.5),
            .init("density", "Density", 0.4),
            .init("glow", "Glow", 0.5),
            .init("sun", "Sun Size", 0.5),
        ]
        case .aurora: [
            .init("speed", "Speed", 0.3),
            .init("height", "Height", 0.5),
            .init("waviness", "Waviness", 0.5),
            .init("intensity", "Intensity", 0.6),
        ]
        case .cells: [
            .init("scale", "Scale", 0.4),
            .init("speed", "Speed", 0.3),
            .init("edge", "Edge", 0.3),
            .init("fill", "Fill", 0.5),
        ]
        case .starfield: [
            .init("speed", "Speed", 0.4),
            .init("density", "Density", 0.5),
            .init("streak", "Streak", 0.3),
            .init("twinkle", "Twinkle", 0.3),
        ]
        case .metaballs: [
            .init("count", "Count", 0.5),
            .init("size", "Size", 0.5),
            .init("speed", "Speed", 0.3),
            .init("softness", "Softness", 0.4),
        ]
        case .bars: [
            .init("count", "Count", 0.3),
            .init("angle", "Angle", 0.25),
            .init("speed", "Speed", 0.3),
            .init("sharpness", "Sharpness", 0.6),
        ]
        case .marble: [
            .init("scale", "Scale", 0.4),
            .init("speed", "Speed", 0.3),
            .init("turbulence", "Turbulence", 0.5),
            .init("ridges", "Ridges", 0.3),
        ]
        case .spiral: [
            .init("arms", "Arms", 0.3),
            .init("twist", "Twist", 0.4),
            .init("speed", "Speed", 0.3),
            .init("thickness", "Thickness", 0.5),
        ]
        case .hexagons: [
            .init("scale", "Scale", 0.4),
            .init("speed", "Speed", 0.3),
            .init("outline", "Outline", 0.3),
            .init("random", "Random", 0.3),
        ]
        case .sunburst: [
            .init("rays", "Rays", 0.4),
            .init("speed", "Speed", 0.3),
            .init("softness", "Softness", 0.4),
            .init("core", "Core Glow", 0.5),
        ]
        case .fluid: [
            .init("scale", "Scale", 0.35),
            .init("speed", "Speed", 0.3),
            .init("flow", "Flow", 0.55),
            .init("gloss", "Gloss", 0.5),
            .init("softness", "Softness", 0.5),
            .init("swirl", "Swirl", 0.3),
        ]
        }
    }

    /// どのレイヤーにもある設定(色相とパレットの送り)
    static let commonSpecs: [ParameterSpec] = [
        .init("hue", "Hue Shift", 0),
        .init("scroll", "Color Scroll", 0),
    ]
}
