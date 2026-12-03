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

/// 1 シーン分の映像。レイヤーを 1〜2 枚重ね、エフェクト(最大 8 つ)と仕上げをかける
struct GroundPatch: Hashable, Codable {
    var layers: [GroundLayer] = [GroundLayer()]
    var blendMode: LayerBlendMode = .screen
    /// 2 枚目のレイヤーの濃さ
    var layerMix = GroundParameter(value: 0.5)
    /// 上から順にかけるエフェクト
    var effects: [GroundEffect] = []
    /// 仕上げ(キーは PostSpecs)
    var post: ParameterValues = [:]

    static let maxLayers = 2
    static let maxEffects = 8

    init(layers: [GroundLayer] = [GroundLayer()], blendMode: LayerBlendMode = .screen, layerMix: GroundParameter = GroundParameter(value: 0.5),
         effects: [GroundEffect] = [], post: ParameterValues = [:]) {
        self.layers = layers
        self.blendMode = blendMode
        self.layerMix = layerMix
        self.effects = effects
        self.post = post
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layers = try container.decodeIfPresent([GroundLayer].self, forKey: .layers) ?? [GroundLayer()]
        if layers.isEmpty { layers = [GroundLayer()] }
        blendMode = try container.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .screen
        layerMix = try container.decodeIfPresent(GroundParameter.self, forKey: .layerMix) ?? GroundParameter(value: 0.5)
        effects = try container.decodeIfPresent([GroundEffect].self, forKey: .effects) ?? []
        post = try container.decodeIfPresent(ParameterValues.self, forKey: .post) ?? [:]
    }

    var label: String {
        (layers.map(\.generator.title) + effects.map(\.kind.title)).joined(separator: " + ")
    }
}

/// タイムラインに並べるシーン 1 つ(位置と長さは拍)
struct SceneClip: Hashable, Codable, Identifiable {
    var id = UUID()
    var name: String
    var startBeat: Double
    var lengthBeats: Double
    /// 前のシーン(なければ黒)から切り替わるのにかける拍数
    var fadeInBeats: Double = 0
    /// 黒へ消えるのにかける拍数(すぐ後に次のシーンが始まるときは使わない)
    var fadeOutBeats: Double = 0
    var patch: GroundPatch

    var endBeat: Double { startBeat + lengthBeats }

    init(name: String, startBeat: Double, lengthBeats: Double, patch: GroundPatch) {
        self.name = name
        self.startBeat = startBeat
        self.lengthBeats = lengthBeats
        self.patch = patch
    }
}
