import AppKit
import AVFoundation
import CoreVideo
import Metal
import Observation

/// タイムラインの映像を、曲の音と一緒に動画ファイルへ書き出す。
/// 1 コマずつ描いてから書き込むので、重い場面でもコマが抜けない。描いた絵は CVPixelBuffer に直接書き込む(コピーなし)
@MainActor
@Observable
final class MovieExporter {
    struct Settings: Equatable {
        var range: Range = .wholeSong
        /// ループ素材の長さ(小節)
        var loopBars = 8
        /// ループの終わりを頭へ重ねてつなぎ目をなくす
        var seamlessLoop = true
        var framesPerSecond = 60
        var resolution: Resolution = .hd1080
        var codec: Codec = .h264
        var quality: Quality = .high
        var includesAudio = true

        enum Range: String, CaseIterable, Identifiable {
            case wholeSong, cycle, selection, loop
            var id: Self { self }
            var title: String {
                switch self {
                case .wholeSong: "Whole Song"
                case .cycle: "Cycle Range"
                case .selection: "Selected Regions"
                case .loop: "Loop from Playhead or Selection"
                }
            }
        }

        enum Resolution: String, CaseIterable, Identifiable {
            case hd720, hd1080, qhd1440, uhd4k, vertical1080, square1080
            var id: Self { self }
            var title: String {
                switch self {
                case .hd720: "1280 × 720"
                case .hd1080: "1920 × 1080"
                case .qhd1440: "2560 × 1440"
                case .uhd4k: "3840 × 2160 (4K)"
                case .vertical1080: "1080 × 1920 (Vertical)"
                case .square1080: "1080 × 1080 (Square)"
                }
            }
            var size: (width: Int, height: Int) {
                switch self {
                case .hd720: (1280, 720)
                case .hd1080: (1920, 1080)
                case .qhd1440: (2560, 1440)
                case .uhd4k: (3840, 2160)
                case .vertical1080: (1080, 1920)
                case .square1080: (1080, 1080)
                }
            }
        }

        enum Codec: String, CaseIterable, Identifiable {
            case h264, hevc, proRes422HQ
            var id: Self { self }
            var title: String {
                switch self {
                case .h264: "H.264 (MP4)"
                case .hevc: "HEVC (MP4)"
                case .proRes422HQ: "ProRes 422 HQ (MOV)"
                }
            }
            var fileType: AVFileType { self == .proRes422HQ ? .mov : .mp4 }
            var fileExtension: String { self == .proRes422HQ ? "mov" : "mp4" }
        }

        /// 1 ピクセルを何分割して描くか
        enum Quality: Int, CaseIterable, Identifiable {
            case draft = 1, high = 2, ultra = 3
            var id: Self { self }
            var title: String {
                switch self {
                case .draft: "Draft"
                case .high: "High (4× AA)"
                case .ultra: "Ultra (9× AA)"
                }
            }
        }
    }

    private(set) var isExporting = false
    /// 0...1
    private(set) var progress = 0.0
    private(set) var status = ""
    var errorMessage: String?
    @ObservationIgnored private var isCancelled = false

    func cancel() {
        isCancelled = true
    }

    /// 書き出す範囲(秒)
    static func secondsRange(for settings: Settings, timeline: TimelineStore, transport: TransportState, audio: AudioTrack) -> ClosedRange<Double> {
        func seconds(_ beat: Double) -> Double { transport.seconds(atBeat: beat) }
        switch settings.range {
        case .wholeSong:
            let end = audio.endSeconds > 0 ? audio.endSeconds : seconds(Double(transport.barCount * transport.beatsPerBar))
            return 0...max(end, 0.1)
        case .cycle:
            let start = max(0, seconds(transport.cycleStartBeat))
            return start...max(seconds(transport.cycleEndBeat), start + 0.1)
        case .selection:
            guard let range = timeline.selectionRange else { return 0...0.1 }
            let start = max(0, seconds(range.lowerBound))
            return start...max(seconds(range.upperBound), start + 0.1)
        case .loop:
            let startBeat = timeline.selectionRange?.lowerBound ?? transport.snapped(transport.positionInBeats)
            let start = max(0, seconds(startBeat))
            let end = seconds(startBeat + Double(settings.loopBars * max(transport.beatsPerBar, 1)))
            return start...max(end, start + 0.1)
        }
    }

    func export(settings: Settings, to url: URL, timeline: TimelineStore, transport: TransportState, audio: AudioTrack) async {
        guard !isExporting else { return }
        isExporting = true
        isCancelled = false
        progress = 0
        errorMessage = nil
        defer { isExporting = false }

        transport.stop()
        let range = Self.secondsRange(for: settings, timeline: timeline, transport: transport, audio: audio)
        let videoURL = FileManager.default.temporaryDirectory.appendingPathComponent("Ground-\(UUID().uuidString).\(settings.codec.fileExtension)")
        defer { try? FileManager.default.removeItem(at: videoURL) }
        do {
            status = "Rendering…"
            try await renderVideo(settings: settings, range: range, to: videoURL, timeline: timeline, transport: transport, audio: audio)
            guard !isCancelled else { status = "Cancelled"; return }
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            // ループ素材は音を付けない(DJ ソフトで曲と別に流すため)
            if settings.includesAudio, settings.range != .loop, let audioURL = audio.url {
                status = "Adding audio…"
                try await mux(videoURL: videoURL, audioURL: audioURL, audioOffset: audio.offsetSeconds,
                              range: range, fileType: settings.codec.fileType, to: url)
            } else {
                try FileManager.default.moveItem(at: videoURL, to: url)
            }
            progress = 1
            status = "Done"
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            errorMessage = "Could not export the movie. \(error.localizedDescription)"
            status = ""
        }
    }

    // MARK: - 映像

    private func renderVideo(settings: Settings, range: ClosedRange<Double>, to url: URL,
                             timeline: TimelineStore, transport: TransportState, audio: AudioTrack) async throws {
        let (width, height) = settings.resolution.size
        let fps = settings.framesPerSecond
        let length = range.upperBound - range.lowerBound
        let frameCount = max(1, Int((length * Double(fps)).rounded(.up)))
        let renderer = try GroundRenderer()
        renderer.resetHistory()

        var textureCache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, renderer.device, nil, &textureCache)
        guard let textureCache else { throw ExportError.noMetal }

        let writer = try AVAssetWriter(outputURL: url, fileType: settings.codec.fileType)
        var outputSettings: [String: Any] = [
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        switch settings.codec {
        case .h264:
            outputSettings[AVVideoCodecKey] = AVVideoCodecType.h264
            outputSettings[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: Int(Double(width * height * fps) * 0.35),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps,
            ]
        case .hevc:
            outputSettings[AVVideoCodecKey] = AVVideoCodecType.hevc
            outputSettings[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: Int(Double(width * height * fps) * 0.22),
                AVVideoMaxKeyFrameIntervalKey: fps,
            ]
        case .proRes422HQ:
            outputSettings[AVVideoCodecKey] = AVVideoCodecType.proRes422HQ
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ExportError.writerFailed }
        writer.startSession(atSourceTime: .zero)

        let frameDuration = 1 / Double(fps)
        let tracks = timeline.tracks
        // ループの継ぎ目: 最後の 1 小節(長さの 1/4 まで)で、頭の手前の映像へ重ねていく
        let barSeconds = Double(max(transport.beatsPerBar, 1)) * 60 / max(transport.tempo(at: transport.beat(atSeconds: range.upperBound)), 1)
        let blendSeconds = settings.range == .loop && settings.seamlessLoop ? min(barSeconds, length / 4) : 0
        let textureAttributes = [kCVMetalTextureUsage as String: NSNumber(value: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue)] as CFDictionary

        for index in 0..<frameCount {
            if isCancelled { break }
            let offset = Double(index) * frameDuration
            let seconds = range.lowerBound + offset
            // 書き出し中に編集されても変わらないよう、最初に取った内容で描く
            var frame = TimelineFrames.frame(tracks: tracks, transport: transport, audio: audio,
                                             beat: transport.beat(atSeconds: seconds), samples: settings.quality.rawValue)
            if blendSeconds > 0, offset > length - blendSeconds {
                // ループの頭(range.lowerBound)へ続く映像を重ねる。最後のコマの次がちょうど頭になる
                let k = (offset - (length - blendSeconds)) / blendSeconds
                let weight = Float(k * k * (3 - 2 * k))
                let wrapped = TimelineFrames.frame(tracks: tracks, transport: transport, audio: audio,
                                                   beat: transport.beat(atSeconds: seconds - length), samples: settings.quality.rawValue)
                frame.scenes = frame.scenes.map { scaled($0, by: 1 - weight) } + wrapped.scenes.map { scaled($0, by: weight) }
                frame.texts = frame.texts.map { LyricLayer(text: $0.text, opacity: $0.opacity * Double(1 - weight)) }
                    + wrapped.texts.map { LyricLayer(text: $0.text, opacity: $0.opacity * Double(weight)) }
            }

            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? ExportError.writerFailed }
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            guard let pixelBuffer else { throw ExportError.writerFailed }
            var metalTexture: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, pixelBuffer, textureAttributes, .bgra8Unorm, width, height, 0, &metalTexture)
            guard let metalTexture, let texture = CVMetalTextureGetTexture(metalTexture),
                  let commandBuffer = renderer.queue.makeCommandBuffer() else { throw ExportError.noMetal }
            renderer.encode(frame, into: texture, commandBuffer: commandBuffer)
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                commandBuffer.addCompletedHandler { _ in continuation.resume() }
                commandBuffer.commit()
            }
            guard adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))) else {
                throw writer.error ?? ExportError.writerFailed
            }
            _ = metalTexture
            progress = Double(index + 1) / Double(frameCount) * 0.95
            status = "Rendering frame \(index + 1) of \(frameCount)…"
            await Task.yield()
        }
        CVMetalTextureCacheFlush(textureCache, 0)

        input.markAsFinished()
        if isCancelled {
            writer.cancelWriting()
            return
        }
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? ExportError.writerFailed }
    }

    /// シーンの濃さを掛ける
    private func scaled(_ values: [Float], by weight: Float) -> [Float] {
        var values = values
        values[GroundLayout.brightness] *= weight
        return values
    }

    // MARK: - 音

    /// 映像に曲の該当部分を重ねる。映像は描いたまま(再圧縮しない)
    private func mux(videoURL: URL, audioURL: URL, audioOffset: Double, range: ClosedRange<Double>,
                     fileType: AVFileType, to url: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let videoDuration = try await videoAsset.load(.duration)
        if let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
           let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: videoTrack, at: .zero)
        }

        let audioAsset = AVURLAsset(url: audioURL)
        let audioDuration = try await audioAsset.load(.duration).seconds
        if let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let sourceStart = max(0, range.lowerBound - audioOffset)
            let insertAt = max(0, audioOffset - range.lowerBound)
            let length = min(range.upperBound - range.lowerBound - insertAt, audioDuration - sourceStart)
            if length > 0 {
                let scale: CMTimeScale = 48000
                try track.insertTimeRange(
                    CMTimeRange(start: CMTime(seconds: sourceStart, preferredTimescale: scale),
                                duration: CMTime(seconds: length, preferredTimescale: scale)),
                    of: audioTrack, at: CMTime(seconds: insertAt, preferredTimescale: scale))
            }
        }

        // 映像はそのまま、音だけ AAC にする。だめなら全体を高画質で書き直す
        do {
            guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
                throw ExportError.writerFailed
            }
            try await session.export(to: url, as: fileType)
        } catch {
            if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.removeItem(at: url) }
            guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                throw ExportError.writerFailed
            }
            try await session.export(to: url, as: fileType)
        }
    }

    enum ExportError: LocalizedError {
        case noMetal
        case writerFailed

        var errorDescription: String? {
            switch self {
            case .noMetal: "Metal is not available on this Mac."
            case .writerFailed: "The movie file could not be written."
            }
        }
    }
}
