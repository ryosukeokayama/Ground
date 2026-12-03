import Foundation

/// 模様にかけるエフェクト。先頭の 5 つは Tidy TL と同じ(設定の意味も同じ)
enum GroundEffectKind: String, Codable, CaseIterable, Identifiable {
    /// 縦溝のガラス越しに見たように、細い帯ごとにずらす
    case glass
    /// 波打つようにゆがめる
    case distortion
    /// 鏡を組み合わせたようにひし形・放射状に折り返す
    case kaleidoscope
    /// 色を反転する
    case invert
    /// 粒子を足す
    case grain
    /// 左右・上下・四方に折り返す
    case mirror
    /// モザイク
    case pixelate
    /// 中心をねじる
    case swirl
    /// 並べて敷き詰める
    case tile
    /// 拡大・回転・上下の位置
    case transform
    /// 魚眼レンズ
    case fisheye
    /// 色の段数を減らす
    case posterize
    /// 色相を回す
    case hueShift
    /// 網点
    case halftone
    /// 水面の波紋
    case ripple

    var id: Self { self }

    var title: String {
        switch self {
        case .glass: "Glass"
        case .distortion: "Distortion"
        case .kaleidoscope: "Kaleidoscope"
        case .invert: "Invert Colors"
        case .grain: "Grain"
        case .mirror: "Mirror"
        case .pixelate: "Pixelate"
        case .swirl: "Swirl"
        case .tile: "Tile"
        case .transform: "Transform"
        case .fisheye: "Fisheye"
        case .posterize: "Posterize"
        case .hueShift: "Hue Shift"
        case .halftone: "Halftone"
        case .ripple: "Ripple"
        }
    }

    var systemImage: String {
        switch self {
        case .glass: "rectangle.split.3x1"
        case .distortion: "scribble.variable"
        case .kaleidoscope: "diamond"
        case .invert: "circle.righthalf.filled"
        case .grain: "aqi.medium"
        case .mirror: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .pixelate: "squareshape.split.3x3"
        case .swirl: "hurricane"
        case .tile: "square.grid.2x2"
        case .transform: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"
        case .fisheye: "circle.circle.fill"
        case .posterize: "square.stack.3d.down.forward"
        case .hueShift: "paintpalette"
        case .halftone: "circle.grid.3x3.fill"
        case .ripple: "dot.radiowaves.left.and.right"
        }
    }

    var shaderIndex: Float {
        Float(Self.allCases.firstIndex(of: self) ?? 0)
    }

    /// 設定項目(最大 4 つ)
    var specs: [ParameterSpec] {
        switch self {
        case .glass: [
            .init("strips", "Strips", 0.4),
            .init("refraction", "Refraction", 0.5),
            .init("direction", "Horizontal", 0),
            .init("shading", "Shading", 0.5),
        ]
        case .distortion: [
            .init("amount", "Amount", 0.4),
            .init("frequency", "Frequency", 0.4),
            .init("speed", "Speed", 0.3),
        ]
        case .kaleidoscope: [
            .init("segments", "Segments", 0.3),
            .init("rotation", "Rotation", 0),
            .init("zoom", "Zoom", 0.5),
            .init("spin", "Spin", 0),
        ]
        case .invert: [
            .init("amount", "Amount", 1),
        ]
        case .grain: [
            .init("amount", "Amount", 0.3),
        ]
        case .mirror: [
            .init("mode", "Mode", 0.5),
            .init("offset", "Offset", 0),
        ]
        case .pixelate: [
            .init("size", "Size", 0.4),
        ]
        case .swirl: [
            .init("amount", "Amount", 0.4),
            .init("radius", "Radius", 0.5),
            .init("speed", "Wobble", 0.3),
        ]
        case .tile: [
            .init("count", "Count", 0.2),
            .init("mirrored", "Mirrored", 1),
        ]
        case .transform: [
            .init("zoom", "Zoom", 0.5),
            .init("rotation", "Rotation", 0),
            .init("spin", "Spin", 0.5),
            .init("offset", "Vertical", 0.5),
        ]
        case .fisheye: [
            .init("amount", "Amount", 0.7),
        ]
        case .posterize: [
            .init("levels", "Levels", 0.3),
        ]
        case .hueShift: [
            .init("amount", "Amount", 0.25),
            .init("speed", "Cycle", 0),
        ]
        case .halftone: [
            .init("size", "Dot Size", 0.4),
            .init("amount", "Amount", 1),
            .init("angle", "Angle", 0.5),
        ]
        case .ripple: [
            .init("amount", "Amount", 0.4),
            .init("frequency", "Frequency", 0.4),
            .init("speed", "Speed", 0.4),
        ]
        }
    }
}

/// 模様にかけるエフェクト 1 つ
struct GroundEffect: Hashable, Codable, Identifiable {
    var id = UUID()
    var kind: GroundEffectKind
    var parameters: ParameterValues = [:]
    var isEnabled = true

    init(kind: GroundEffectKind, parameters: ParameterValues = [:]) {
        self.kind = kind
        self.parameters = parameters
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decode(GroundEffectKind.self, forKey: .kind)
        parameters = try container.decodeIfPresent(ParameterValues.self, forKey: .parameters) ?? [:]
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }
}

/// 画面全体の仕上げ(シーンを描いたあとにかける)
enum PostSpecs {
    static let bloom = ParameterSpec("bloom", "Bloom", 0.35)
    static let bloomThreshold = ParameterSpec("bloomThreshold", "Threshold", 0.5)
    static let bloomRadius = ParameterSpec("bloomRadius", "Radius", 0.5)
    static let trails = ParameterSpec("trails", "Trails", 0)
    static let trailZoom = ParameterSpec("trailZoom", "Trail Zoom", 0.5)
    static let trailRotate = ParameterSpec("trailRotate", "Trail Rotate", 0.5)
    static let chroma = ParameterSpec("chroma", "RGB Split", 0)
    static let vignette = ParameterSpec("vignette", "Vignette", 0.3)
    static let grain = ParameterSpec("grain", "Film Grain", 0.1)
    static let scanlines = ParameterSpec("scanlines", "Scanlines", 0)
    static let exposure = ParameterSpec("exposure", "Exposure", 0.5)
    static let contrast = ParameterSpec("contrast", "Contrast", 0.5)
    static let saturation = ParameterSpec("saturation", "Saturation", 0.5)
    static let flash = ParameterSpec("flash", "Flash", 0)

    /// 画面に出す順番(見出しごと)
    static let groups: [PostGroup] = [
        PostGroup(title: "Glow", specs: [bloom, bloomThreshold, bloomRadius]),
        PostGroup(title: "Trails", specs: [trails, trailZoom, trailRotate]),
        PostGroup(title: "Lens", specs: [chroma, vignette, grain, scanlines]),
        PostGroup(title: "Color", specs: [exposure, contrast, saturation, flash]),
    ]
}

/// 仕上げの見出し 1 つ分
struct PostGroup: Identifiable {
    var title: String
    var specs: [ParameterSpec]
    var id: String { title }
}

/// 2 つのレイヤーの重ね方
enum LayerBlendMode: String, Codable, CaseIterable, Identifiable {
    case mix, add, screen, multiply, difference, lighten

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}
