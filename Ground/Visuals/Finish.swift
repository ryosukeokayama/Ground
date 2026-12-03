import Foundation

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
