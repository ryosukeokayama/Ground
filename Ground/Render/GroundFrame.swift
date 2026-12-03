import Foundation

/// シェーダーに渡す値の並び。GroundShaders.metal の同じ名前の定数とそろえる
enum GroundLayout {
    static let count = 176

    static let time = 0
    /// シーンの濃さ(フェード)
    static let brightness = 1
    static let beatPhase = 2
    static let layerCount = 3
    static let blendMode = 4
    static let layerMix = 5
    /// 1 ピクセルを縦横何分割して描くか(アンチエイリアス)
    static let samples = 6

    /// レイヤー: [+0] 模様 [+1] 色の数 [+2] Hue Shift [+3] Color Scroll [+4..+9] 模様の設定 6 つ
    /// [+12..+35] 色 6 つ(OKLab の L, a, b, 位置)
    static let layerBase = 8
    static let layerStride = 48
    static let maxGeneratorParameters = 6

    static let effectCount = 104
    static let effectBase = 105
    static let effectStride = 5

    static let bloom = 148
    static let bloomThreshold = 149
    static let bloomRadius = 150
    static let chroma = 151
    static let vignette = 152
    static let grain = 153
    static let scanlines = 154
    static let trails = 155
    static let trailZoom = 156
    static let trailRotate = 157
    static let exposure = 158
    static let contrast = 159
    static let saturation = 160
    static let flash = 161

    /// ガラスの文字の屈折とすりガラス具合
    static let glassRefraction = 164
    static let glassFrost = 165
    /// 文字のテクスチャがあるか(描くときに GroundRenderer が入れる)
    static let hasSolidText = 166
    static let hasGlassText = 167

    static let postIndices: [(ParameterSpec, Int)] = [
        (PostSpecs.bloom, bloom), (PostSpecs.bloomThreshold, bloomThreshold), (PostSpecs.bloomRadius, bloomRadius),
        (PostSpecs.chroma, chroma), (PostSpecs.vignette, vignette), (PostSpecs.grain, grain),
        (PostSpecs.scanlines, scanlines), (PostSpecs.trails, trails), (PostSpecs.trailZoom, trailZoom),
        (PostSpecs.trailRotate, trailRotate), (PostSpecs.exposure, exposure), (PostSpecs.contrast, contrast),
        (PostSpecs.saturation, saturation), (PostSpecs.flash, flash),
    ]
}

/// エフェクトトラックのエフェクト 1 つ分の値の並び。GroundShaders.metal の groundScreenEffect とそろえる
enum ScreenEffectLayout {
    static let count = 16
    static let kind = 0
    /// 強さ(フェード・点滅の明るさを掛けたもの)
    static let amount = 1
    /// 白 / 黒、ガラスの模様、歪みの向き
    static let variant = 2
    /// 分割したときの場所(左上 x, y と幅・高さ。0...1)
    static let rectX = 3
    static let rectY = 4
    static let rectWidth = 5
    static let rectHeight = 6
    static let time = 7
    static let scale = 8
    static let speed = 9
}

/// 1 コマ分の描く内容。シーンは濃さを掛けて足し合わせる(フェード中・トラックが重なったとき・ループの継ぎ目)
struct GroundFrame {
    /// シーンごとの値(GroundLayout.count 個ずつ。濃さは [brightness] に入っている)
    var scenes: [[Float]]
    /// 仕上げの値(GroundLayout の post の位置だけ使う)
    var post: [Float]
    /// 重ねる歌詞(奥から順)
    var texts: [LyricLayer] = []
    /// 映像と歌詞を重ねた画面にかけるエフェクト(かける順。値の並びは ScreenEffectLayout)
    var effects: [[Float]] = []

    static let black = GroundFrame(scenes: [], post: GroundEvaluator.defaultPost)
}

/// シーンの設定を、その時刻のシェーダーの値にする
enum GroundEvaluator {
    static var defaultPost: [Float] {
        var values = [Float](repeating: 0, count: GroundLayout.count)
        for (spec, index) in GroundLayout.postIndices { values[index] = Float(spec.defaultValue) }
        return values
    }

    static func sceneValues(for patch: GroundPatch, seconds: Double, beat: Double, weight: Double,
                            samples: Int, levels: ReactionLevels) -> [Float] {
        var values = [Float](repeating: 0, count: GroundLayout.count)
        values[GroundLayout.time] = Float(seconds.truncatingRemainder(dividingBy: 3600))
        values[GroundLayout.brightness] = Float(weight)
        values[GroundLayout.beatPhase] = Float(beat - beat.rounded(.down))
        values[GroundLayout.samples] = Float(max(1, min(samples, 4)))
        let layers = patch.layers.prefix(GroundPatch.maxLayers)
        values[GroundLayout.layerCount] = Float(layers.count)
        values[GroundLayout.blendMode] = patch.blendMode.shaderIndex
        values[GroundLayout.layerMix] = Float(patch.layerMix.resolved(levels: levels))

        for (layerIndex, layer) in layers.enumerated() {
            let base = GroundLayout.layerBase + layerIndex * GroundLayout.layerStride
            values[base] = layer.generator.shaderIndex
            values[base + 2] = Float(layer.parameters.value(GroundGenerator.commonSpecs[0]).resolved(levels: levels))
            values[base + 3] = Float(layer.parameters.value(GroundGenerator.commonSpecs[1]).resolved(levels: levels))
            for (index, spec) in layer.generator.specs.prefix(GroundLayout.maxGeneratorParameters).enumerated() {
                values[base + 4 + index] = Float(layer.parameters.value(spec).resolved(levels: levels))
            }
            let stops = layer.colors.sorted { $0.position < $1.position }.prefix(GroundPalette.maxColors)
            values[base + 1] = Float(stops.count)
            for (index, stop) in stops.enumerated() {
                let lab = (RGB(hex: stop.hex) ?? .white).oklab
                let colorBase = base + 12 + index * 4
                values[colorBase] = lab.x
                values[colorBase + 1] = lab.y
                values[colorBase + 2] = lab.z
                values[colorBase + 3] = Float(min(max(stop.position, 0), 1))
            }
        }

        let effects = patch.effects.filter(\.isEnabled).prefix(GroundPatch.maxEffects)
        values[GroundLayout.effectCount] = Float(effects.count)
        for (index, effect) in effects.enumerated() {
            let base = GroundLayout.effectBase + index * GroundLayout.effectStride
            values[base] = effect.kind.shaderIndex
            for (p, spec) in effect.kind.specs.prefix(4).enumerated() {
                values[base + 1 + p] = Float(effect.parameters.value(spec).resolved(levels: levels))
            }
        }
        return values
    }

    static func postValues(for patch: GroundPatch, levels: ReactionLevels) -> [Float] {
        var values = [Float](repeating: 0, count: GroundLayout.count)
        for (spec, index) in GroundLayout.postIndices {
            values[index] = Float(patch.post.value(spec).resolved(levels: levels))
        }
        return values
    }

    /// 1 つのシーンだけを描くコマ(プリセットの見本など)
    static func frame(for patch: GroundPatch, seconds: Double, beat: Double = 0, samples: Int = 1,
                      levels: ReactionLevels = .silent) -> GroundFrame {
        GroundFrame(scenes: [sceneValues(for: patch, seconds: seconds, beat: beat, weight: 1, samples: samples, levels: levels)],
                    post: postValues(for: patch, levels: levels))
    }
}
