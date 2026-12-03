import Foundation

/// タイムラインのその拍の映像(1 コマ分)を組み立てる。プレビュー・本番出力・書き出しで同じものを使う
@MainActor
enum TimelineFrames {
    /// 反応のもとの値(曲の帯域 + BPM から作る拍)
    static func levels(atBeat beat: Double, transport: TransportState, audio: AudioTrack) -> ReactionLevels {
        let seconds = transport.seconds(atBeat: beat)
        let phase = beat - beat.rounded(.down)
        let barPosition = beat / Double(max(transport.beatsPerBar, 1))
        let barPhase = barPosition - barPosition.rounded(.down)
        var values: [AudioBand: Double] = [
            .beat: beat >= 0 ? exp(-phase * 5) : 0,
            .bar: beat >= 0 ? exp(-barPhase * 4) : 0,
            .barRamp: beat >= 0 ? barPhase : 0,
        ]
        for band in [AudioBand.level, .bass, .mid, .high] {
            values[band] = audio.bandValue(band, atSeconds: seconds)
        }
        return ReactionLevels(values: values)
    }

    /// その拍のコマ。上のトラックほど手前で、同じレーンで重なったときは後から置いたリージョンが手前。
    /// 手前のリージョンがフェード中なら、その分だけ奥の映像(なければ黒)が透ける
    static func frame(tracks: [Track], transport: TransportState, audio: AudioTrack, beat: Double, samples: Int) -> GroundFrame {
        let seconds = transport.seconds(atBeat: beat)
        let levels = levels(atBeat: beat, transport: transport, audio: audio)

        var scenes: [[Float]] = []
        var post = [Float](repeating: 0, count: GroundLayout.count)
        var postWeight: Float = 0
        var remaining = 1.0
        for track in tracks where track.kind == .visual {
            for lane in track.lanes where lane.kind == .visual {
                let active = lane.regions.filter { $0.contains(beat: beat) }.sorted { $0.serial > $1.serial }
                for region in active {
                    guard remaining > 0.001, let patch = region.visualPatch else { continue }
                    let weight = region.weight(at: beat)
                    let contribution = remaining * weight
                    remaining *= 1 - weight
                    guard contribution > 0.001 else { continue }
                    // 無色のリージョンは何も描かず、奥を隠すだけ(黒になる)
                    if !patch.isColorless {
                        // 明るさ = リージョンの Brightness × レーンの明るさのオートメーション(奥の映像の透け具合は変えない)
                        let brightness = patch.brightness.resolved(levels: levels) * lane.brightness(at: beat)
                        scenes.append(GroundEvaluator.sceneValues(for: patch, seconds: seconds, beat: beat, weight: contribution * brightness,
                                                                  samples: samples, levels: levels))
                    }
                    // 仕上げは映っている割合で混ぜる
                    let values = GroundEvaluator.postValues(for: patch, levels: levels)
                    for (_, index) in GroundLayout.postIndices { post[index] += values[index] * Float(contribution) }
                    postWeight += Float(contribution)
                }
            }
        }
        if postWeight > 0 {
            for (_, index) in GroundLayout.postIndices { post[index] /= postWeight }
        } else {
            post = GroundEvaluator.defaultPost
        }

        // 歌詞とエフェクト: 下のトラックから順に重ねる(上のトラックほど手前)。
        // 例: 下から グラデーション → ディストーション → 文字 → ノイズ → 点滅 なら、文字は歪まず、ノイズと点滅は文字にもかかる。
        // 映像トラックはどこに置いても、いちばん下でまとめて描く
        var overlays: [FrameOverlay] = []
        for track in tracks.reversed() {
            for lane in track.lanes {
                // 同じレーンでは後から置いたものが手前
                let active = lane.regions.filter { $0.contains(beat: beat) }.sorted { $0.serial < $1.serial }
                switch lane.kind {
                case .visual:
                    break
                case .text:
                    let layers = active.compactMap { region in
                        region.lyricText.map { LyricLayer(text: $0, opacity: region.weight(at: beat)) }
                    }
                    if !layers.isEmpty { overlays.append(.text(layers)) }
                case .effect:
                    for region in active {
                        guard let effect = region.screenEffect,
                              let values = effectValues(effect, region: region, beat: beat, seconds: seconds, levels: levels) else { continue }
                        overlays.append(.effect(values))
                    }
                }
            }
        }
        return GroundFrame(scenes: scenes, post: post, overlays: overlays)
    }

    /// エフェクト 1 つ分のシェーダーの値。今は何もかからないときは nil
    static func effectValues(_ effect: ScreenEffect, region: Region, beat: Double, seconds: Double, levels: ReactionLevels) -> [Float]? {
        var amount = effect.amount.resolved(levels: levels) * region.weight(at: beat)
        var values = [Float](repeating: 0, count: ScreenEffectLayout.count)
        values[ScreenEffectLayout.kind] = effect.kind.shaderIndex
        values[ScreenEffectLayout.time] = Float(seconds.truncatingRemainder(dividingBy: 3600))
        values[ScreenEffectLayout.scale] = Float(effect.scale)
        values[ScreenEffectLayout.speed] = Float(effect.speed)
        let progress = region.lengthBeats > 0 ? (beat - region.startBeat) / region.lengthBeats : 0
        let interval = effect.rate(at: progress).intervalBeats ?? 1
        let position = beat / interval
        let step = Int(position.rounded(.down))
        let phase = position - position.rounded(.down)
        // Fade が 0 なら間隔の前半だけぱっと点いて消える。上げると、点いてから間隔のその割合をかけて消えていく
        let fade = min(max(effect.fade, 0), 1)
        let fading = fade > 0.001 ? pow(max(0, 1 - phase / fade), 2) : 0
        let blink = fade > 0.001 ? fading : (phase < 0.5 ? 1.0 : 0.0)

        switch effect.kind {
        case .flash:
            amount *= blink
            values[ScreenEffectLayout.variant] = effect.flashMode == .black ? 1 : 0
        case .segmentFlash:
            let count = effect.segments.count
            let index = effect.segmentOrder.segment(step: step, count: count, fixedIndex: effect.segmentIndex)
            // 順に動かすときは 1 か所ずつ次の場所まで点けたままにし(Fade を上げると消えていく)、1 か所だけのときは点滅させる
            amount *= effect.segmentOrder == .fixed ? blink : (fade > 0.001 ? fading : 1)
            let rect = effect.segments.rect(index)
            // 1 の位: 白(0)か黒(1)、2 の位: 反転(選んだ場所以外にかける)
            values[ScreenEffectLayout.variant] = (effect.flashMode == .black ? 1 : 0) + (effect.segmentInverted ? 2 : 0)
            values[ScreenEffectLayout.rectX] = Float(rect.x)
            values[ScreenEffectLayout.rectY] = Float(rect.y)
            values[ScreenEffectLayout.rectWidth] = Float(rect.width)
            values[ScreenEffectLayout.rectHeight] = Float(rect.height)
        case .hueInvert:
            let level = levels[effect.source]
            let edge = 0.04
            let t = min(max((level - (effect.threshold - edge)) / (edge * 2), 0), 1)
            amount *= t * t * (3 - 2 * t)
        case .glass:
            values[ScreenEffectLayout.variant] = effect.glassPattern.shaderIndex
        case .distort:
            values[ScreenEffectLayout.variant] = effect.distortDirection.shaderIndex
        case .noise:
            values[ScreenEffectLayout.variant] = effect.noiseStyle.shaderIndex
        }
        guard amount > 0.001 else { return nil }
        values[ScreenEffectLayout.amount] = Float(min(max(amount, 0), 1))
        return values
    }
}
