import Foundation

/// 最初から入っているシーンのプリセット
struct ScenePreset: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var category: Category
    var patch: GroundPatch

    enum Category: String, CaseIterable, Identifiable {
        case chill = "Chill"
        case house = "House"
        case techno = "Techno"
        case retro = "Retro"
        case peak = "Peak Time"
        var id: Self { self }
    }
}

// MARK: - 作るための短い書き方

private func v(_ value: Double) -> GroundParameter { GroundParameter(value: value) }

private func react(_ source: AudioBand, _ minimum: Double, _ maximum: Double, sensitivity: Double = 0.5) -> GroundParameter {
    .reacting(source, from: minimum, to: maximum, sensitivity: sensitivity)
}

private func layer(_ generator: GroundGenerator, _ palette: GroundPalette, _ parameters: ParameterValues = [:]) -> GroundLayer {
    GroundLayer(generator: generator, palette: palette, parameters: parameters)
}

private func effect(_ kind: GroundEffectKind, _ parameters: ParameterValues = [:]) -> GroundEffect {
    GroundEffect(kind: kind, parameters: parameters)
}

extension ScenePreset {
    static let all: [ScenePreset] = [
        // MARK: Chill
        ScenePreset(name: "Tide", category: .chill, patch: GroundPatch(
            layers: [layer(.gradients, .tide, ["scale": v(0.35), "speed": v(0.25), "warp": v(0.6)])],
            effects: [effect(.glass, ["strips": v(0.35), "refraction": v(0.5), "shading": v(0.6)])],
            post: ["bloom": v(0.25), "grain": v(0.12)]
        )),
        ScenePreset(name: "Sunset Glass", category: .chill, patch: GroundPatch(
            layers: [layer(.orb, .sunset, ["size": react(.bass, 0.55, 0.7), "height": v(0.6), "softness": v(0.6)])],
            effects: [effect(.glass, ["strips": v(0.55), "refraction": v(0.6), "direction": v(1), "shading": v(0.5)]),
                      effect(.grain, ["amount": v(0.25)])],
            post: ["bloom": v(0.45), "vignette": v(0.4)]
        )),
        ScenePreset(name: "Liquid Ocean", category: .chill, patch: GroundPatch(
            layers: [layer(.marble, .ocean, ["scale": v(0.3), "speed": v(0.2), "turbulence": v(0.6), "ridges": v(0.2)])],
            post: ["bloom": v(0.3), "vignette": v(0.35)]
        )),
        ScenePreset(name: "Aurora Night", category: .chill, patch: GroundPatch(
            layers: [layer(.aurora, .aurora, ["intensity": react(.mid, 0.5, 0.85)]),
                     layer(.starfield, .ice, ["speed": v(0.08), "density": v(0.4), "twinkle": v(0.7)])],
            blendMode: .add, layerMix: v(0.6),
            post: ["bloom": v(0.5), "bloomThreshold": v(0.35)]
        )),
        ScenePreset(name: "Candy Clouds", category: .chill, patch: GroundPatch(
            layers: [layer(.gradients, .candy, ["scale": v(0.25), "speed": v(0.2), "warp": v(0.8), "detail": v(0.7)])],
            effects: [effect(.distortion, ["amount": v(0.25), "frequency": v(0.2), "speed": v(0.2)])],
            post: ["bloom": v(0.2), "saturation": v(0.6)]
        )),

        // MARK: House
        ScenePreset(name: "Vapor Horizon", category: .house, patch: GroundPatch(
            layers: [layer(.horizon, .vapor, ["speed": v(0.35), "glow": react(.bass, 0.35, 0.8), "sun": v(0.55)])],
            post: ["bloom": v(0.6), "scanlines": v(0.25), "chroma": react(.beat, 0.0, 0.35), "vignette": v(0.4)]
        )),
        ScenePreset(name: "Pulse Rings", category: .house, patch: GroundPatch(
            layers: [layer(.rings, .neon, ["count": v(0.35), "speed": v(0.35), "center": react(.bass, 0.2, 0.6), "softness": v(0.8)])],
            effects: [effect(.fisheye, ["amount": v(0.65)])],
            post: ["bloom": v(0.55), "flash": react(.beat, 0, 0.12)]
        )),
        ScenePreset(name: "Disco Kaleido", category: .house, patch: GroundPatch(
            layers: [layer(.plasma, .rave, ["scale": v(0.35), "speed": v(0.3), "complexity": v(0.6)])],
            effects: [effect(.kaleidoscope, ["segments": v(0.4), "zoom": react(.bass, 0.45, 0.6), "spin": v(0.15)])],
            post: ["bloom": v(0.4), "vignette": v(0.5)]
        )),
        ScenePreset(name: "Lava Lamp", category: .house, patch: GroundPatch(
            layers: [layer(.metaballs, .lava, ["count": v(0.6), "size": react(.bass, 0.45, 0.65), "speed": v(0.25), "softness": v(0.5)])],
            post: ["bloom": v(0.55), "bloomThreshold": v(0.4), "grain": v(0.15)]
        )),
        ScenePreset(name: "Golden Rays", category: .house, patch: GroundPatch(
            layers: [layer(.sunburst, .gold, ["rays": v(0.35), "speed": v(0.2), "softness": v(0.6), "core": react(.bass, 0.4, 0.9)])],
            effects: [effect(.grain, ["amount": v(0.2)])],
            post: ["bloom": v(0.6), "vignette": v(0.5)]
        )),

        // MARK: Techno
        ScenePreset(name: "Warp Drive", category: .techno, patch: GroundPatch(
            layers: [layer(.starfield, .ice, ["speed": v(0.6), "density": v(0.7), "streak": react(.bass, 0.3, 0.9), "twinkle": v(0.2)])],
            post: ["bloom": v(0.6), "trails": v(0.55), "trailZoom": v(0.62), "chroma": v(0.15)]
        )),
        ScenePreset(name: "Tunnel Vision", category: .techno, patch: GroundPatch(
            layers: [layer(.tunnel, .mono, ["speed": v(0.5), "segments": v(0.35), "density": v(0.45), "square": v(1), "fog": v(0.6)])],
            post: ["bloom": v(0.35), "flash": react(.beat, 0, 0.18), "contrast": v(0.65)]
        )),
        ScenePreset(name: "Strobe Bars", category: .techno, patch: GroundPatch(
            layers: [layer(.bars, .mono, ["count": v(0.15), "angle": v(0.5), "speed": v(0.4), "sharpness": v(1)])],
            effects: [effect(.transform, ["spin": v(0.55)]), effect(.mirror, ["mode": v(0.9)])],
            post: ["bloom": v(0.3), "flash": react(.beat, 0, 0.3), "exposure": react(.bass, 0.35, 0.6)]
        )),
        ScenePreset(name: "Hex Grid", category: .techno, patch: GroundPatch(
            layers: [layer(.hexagons, .toxic, ["scale": v(0.45), "speed": v(0.4), "outline": react(.high, 0.15, 0.5), "random": v(0.5)])],
            post: ["bloom": v(0.5), "vignette": v(0.5)]
        )),
        ScenePreset(name: "Cell Division", category: .techno, patch: GroundPatch(
            layers: [layer(.cells, .infrared, ["scale": v(0.35), "speed": v(0.4), "edge": react(.bass, 0.2, 0.6), "fill": v(0.3)])],
            effects: [effect(.posterize, ["levels": v(0.5)])],
            post: ["bloom": v(0.35)]
        )),
        ScenePreset(name: "Acid Spiral", category: .techno, patch: GroundPatch(
            layers: [layer(.spiral, .acid, ["arms": v(0.35), "twist": v(0.5), "speed": v(0.4), "thickness": react(.bass, 0.3, 0.6)])],
            effects: [effect(.swirl, ["amount": v(0.3), "radius": v(0.7), "speed": v(0.3)])],
            post: ["bloom": v(0.5), "chroma": react(.bass, 0.05, 0.4)]
        )),

        // MARK: Retro
        ScenePreset(name: "VHS Waves", category: .retro, patch: GroundPatch(
            layers: [layer(.waves, .vapor, ["count": v(0.3), "amplitude": react(.mid, 0.3, 0.7), "speed": v(0.3), "width": v(0.4)])],
            post: ["scanlines": v(0.5), "chroma": v(0.4), "grain": v(0.4), "vignette": v(0.5), "bloom": v(0.3)]
        )),
        ScenePreset(name: "Halftone Sun", category: .retro, patch: GroundPatch(
            layers: [layer(.orb, .sunset, ["size": v(0.55), "height": v(0.55), "softness": v(0.7)])],
            effects: [effect(.halftone, ["size": v(0.45), "amount": v(1), "angle": v(0.5)])],
            post: ["bloom": v(0.2), "grain": v(0.2)]
        )),
        ScenePreset(name: "Pixel Plasma", category: .retro, patch: GroundPatch(
            layers: [layer(.plasma, .neon, ["scale": v(0.3), "speed": v(0.35), "complexity": v(0.4)])],
            effects: [effect(.pixelate, ["size": v(0.45)]), effect(.posterize, ["levels": v(0.25)])],
            post: ["scanlines": v(0.35), "bloom": v(0.3)]
        )),
        ScenePreset(name: "Sakura Tile", category: .retro, patch: GroundPatch(
            layers: [layer(.spiral, .sakura, ["arms": v(0.5), "twist": v(0.3), "speed": v(0.25), "thickness": v(0.5)])],
            effects: [effect(.tile, ["count": v(0.2), "mirrored": v(1)])],
            post: ["bloom": v(0.3), "grain": v(0.2)]
        )),

        // MARK: Peak Time
        ScenePreset(name: "Inferno", category: .peak, patch: GroundPatch(
            layers: [layer(.marble, .lava, ["scale": v(0.45), "speed": v(0.45), "turbulence": v(0.8), "ridges": v(0.6)])],
            effects: [effect(.ripple, ["amount": react(.bass, 0.1, 0.6), "frequency": v(0.3), "speed": v(0.5)])],
            post: ["bloom": v(0.7), "bloomThreshold": v(0.35), "exposure": react(.bass, 0.45, 0.65)]
        )),
        ScenePreset(name: "Prism", category: .peak, patch: GroundPatch(
            layers: [layer(.gradients, .rave, ["scale": v(0.5), "speed": v(0.4), "warp": v(0.7)]),
                     layer(.spiral, .mono, ["arms": v(0.6), "twist": v(0.6), "speed": v(0.5), "thickness": v(0.3)])],
            blendMode: .difference, layerMix: react(.bass, 0.2, 0.8),
            effects: [effect(.kaleidoscope, ["segments": v(0.5), "spin": v(0.1)])],
            post: ["bloom": v(0.45), "chroma": v(0.2)]
        )),
        ScenePreset(name: "Infrared Tunnel", category: .peak, patch: GroundPatch(
            layers: [layer(.tunnel, .infrared, ["speed": v(0.7), "segments": v(0.5), "density": v(0.55), "fog": v(0.4)])],
            effects: [effect(.fisheye, ["amount": v(0.8)])],
            post: ["bloom": v(0.6), "trails": v(0.5), "trailZoom": v(0.6), "flash": react(.beat, 0, 0.15)]
        )),
        ScenePreset(name: "Chrome Liquid", category: .peak, patch: GroundPatch(
            layers: [layer(.marble, .chrome, ["scale": v(0.35), "speed": v(0.35), "turbulence": v(0.7), "ridges": v(0.85)])],
            effects: [effect(.glass, ["strips": v(0.25), "refraction": react(.bass, 0.3, 0.8), "shading": v(0.7)])],
            post: ["bloom": v(0.5), "contrast": v(0.6)]
        )),
        ScenePreset(name: "Deep Space", category: .peak, patch: GroundPatch(
            layers: [layer(.starfield, .midnight, ["speed": v(0.35), "density": v(0.8), "streak": v(0.2), "twinkle": v(0.5)]),
                     layer(.aurora, .vapor, ["height": v(0.4), "intensity": react(.bass, 0.4, 0.9)])],
            blendMode: .add, layerMix: v(0.7),
            post: ["bloom": v(0.55), "trails": v(0.3)]
        )),
    ]

    static func preset(named name: String) -> ScenePreset? {
        all.first { $0.name == name }
    }
}
