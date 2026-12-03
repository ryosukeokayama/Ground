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
                    scenes.append(GroundEvaluator.sceneValues(for: patch, seconds: seconds, beat: beat, weight: contribution,
                                                              samples: samples, levels: levels))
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

        // 歌詞: 奥のトラックから順に重ねる
        var texts: [LyricLayer] = []
        for track in tracks.reversed() where track.kind == .text {
            for lane in track.lanes where lane.kind == .text {
                for region in lane.regions.filter({ $0.contains(beat: beat) }).sorted(by: { $0.serial < $1.serial }) {
                    guard let text = region.lyricText else { continue }
                    texts.append(LyricLayer(text: text, opacity: region.weight(at: beat)))
                }
            }
        }
        // ガラスの屈折・すりガラス具合は、いちばん手前のガラスの文字に合わせる
        if let glass = texts.last(where: { $0.text.style == .glass })?.text {
            post[GroundLayout.glassRefraction] = Float(glass.refraction)
            post[GroundLayout.glassFrost] = Float(glass.frost)
        }

        post[GroundLayout.strobe] = Float(transport.flashLevel(at: beat))
        post[GroundLayout.strobeMode] = transport.flashMode == .black ? 1 : 0
        return GroundFrame(scenes: scenes, post: post, texts: texts)
    }
}
