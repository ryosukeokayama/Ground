import Foundation

/// 模様のレイヤー 1 枚(主体の模様 + 色)
struct GroundLayer: Hashable, Codable, Identifiable {
    var id = UUID()
    var generator: GroundGenerator = .gradients
    /// 模様の設定値と、レイヤー共通の設定値(Hue Shift・Color Scroll)
    var parameters: ParameterValues = [:]
    /// グラデーションの色と位置。2〜6 色
    var colors: [ColorStop] = GroundPalette.tide.stops
    var palette: GroundPalette? = .tide

    init(generator: GroundGenerator = .gradients, palette: GroundPalette = .tide, parameters: ParameterValues = [:]) {
        self.generator = generator
        self.palette = palette
        self.colors = palette.stops
        self.parameters = parameters
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        generator = try container.decodeIfPresent(GroundGenerator.self, forKey: .generator) ?? .gradients
        parameters = try container.decodeIfPresent(ParameterValues.self, forKey: .parameters) ?? [:]
        colors = try container.decodeIfPresent([ColorStop].self, forKey: .colors) ?? GroundPalette.tide.stops
        palette = try container.decodeIfPresent(GroundPalette.self, forKey: .palette)
    }
}

/// 1 シーン分の映像。レイヤーを 1〜2 枚重ねて仕上げをかける(エフェクトはエフェクトトラックでかける)
struct GroundPatch: Hashable, Codable {
    var layers: [GroundLayer] = [GroundLayer()]
    var blendMode: LayerBlendMode = .screen
    /// 2 枚目のレイヤーの濃さ
    var layerMix = GroundParameter(value: 0.5)
    /// 仕上げ(キーは PostSpecs)
    var post: ParameterValues = [:]
    /// 無色(模様を描かず黒にする。歌詞やエフェクトだけを見せたいとき)
    var isColorless = false
    /// 明るさ(1 = 100%。音に反応させられる。時間で変えるときは映像レーンの明るさのオートメーションを使う)
    var brightness = GroundParameter(value: 1)

    static let maxLayers = 2

    init(layers: [GroundLayer] = [GroundLayer()], blendMode: LayerBlendMode = .screen, layerMix: GroundParameter = GroundParameter(value: 0.5),
         post: ParameterValues = [:]) {
        self.layers = layers
        self.blendMode = blendMode
        self.layerMix = layerMix
        self.post = post
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layers = try container.decodeIfPresent([GroundLayer].self, forKey: .layers) ?? [GroundLayer()]
        if layers.isEmpty { layers = [GroundLayer()] }
        blendMode = try container.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .screen
        layerMix = try container.decodeIfPresent(GroundParameter.self, forKey: .layerMix) ?? GroundParameter(value: 0.5)
        post = try container.decodeIfPresent(ParameterValues.self, forKey: .post) ?? [:]
        isColorless = try container.decodeIfPresent(Bool.self, forKey: .isColorless) ?? false
        brightness = try container.decodeIfPresent(GroundParameter.self, forKey: .brightness) ?? GroundParameter(value: 1)
    }

    var label: String {
        if isColorless { return "No Color" }
        return layers.map(\.generator.title).joined(separator: " + ")
    }
}
