import Metal

/// Ground の映像を Metal で描く。プレビュー・本番出力・書き出し・プリセットの見本で同じ描き方をする。
/// Trails は前のコマを使うので、描き先ごとに別のインスタンスを使う
@MainActor
final class GroundRenderer {
    static let device = MTLCreateSystemDefaultDevice()

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let scenePipeline: MTLComputePipelineState
    private let feedbackPipeline: MTLComputePipelineState
    private let prefilterPipeline: MTLComputePipelineState
    private let blurPipeline: MTLComputePipelineState
    private let compositePipeline: MTLComputePipelineState
    private let screenEffectPipeline: MTLComputePipelineState
    private let textPipeline: MTLComputePipelineState

    /// 途中の絵(リニアの HDR)
    private var sceneTextures: [MTLTexture] = []
    private var historyTextures: [MTLTexture] = []
    private var bloomTextures: [MTLTexture] = []
    /// 歌詞・エフェクトを重ねるときの、仕上げ後の絵(交互に使う)
    private var effectTextures: [MTLTexture] = []
    private var size = (width: 0, height: 0)
    private var historyIndex = 0
    private var historyIsValid = false
    private var frameIndex: Float = 0
    /// 歌詞トラックごとの文字(同じコマに出ている歌詞トラックの順に使う)
    private var textRasterizers: [TextRasterizer] = []
    /// 文字がないときに渡す透明の 1 ピクセル
    private let emptyTexture: MTLTexture?

    init() throws {
        guard let device = Self.device,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { throw RendererError.unavailable }
        self.device = device
        self.queue = queue
        func pipeline(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else { throw RendererError.unavailable }
            return try device.makeComputePipelineState(function: function)
        }
        scenePipeline = try pipeline("groundScene")
        feedbackPipeline = try pipeline("groundFeedback")
        prefilterPipeline = try pipeline("groundBloomPrefilter")
        blurPipeline = try pipeline("groundBlur")
        compositePipeline = try pipeline("groundComposite")
        screenEffectPipeline = try pipeline("groundScreenEffect")
        textPipeline = try pipeline("groundText")
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        emptyTexture = device.makeTexture(descriptor: descriptor)
        var clear: UInt32 = 0
        emptyTexture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &clear, bytesPerRow: 4)
    }

    /// Trails の元になる前のコマを捨てる(シーク・書き出しの頭で呼ぶ)
    func resetHistory() {
        historyIsValid = false
    }

    /// target(bgra8Unorm、shaderWrite 可)へ 1 コマ描く命令を積む
    func encode(_ frame: GroundFrame, into target: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let width = target.width, height = target.height
        guard width > 0, height > 0 else { return }
        prepareTextures(width: width, height: height)
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }

        // 1. シーン(切り替え中は足し合わせる)
        let scenes = frame.scenes.isEmpty ? [GroundEvaluator.blankScene] : frame.scenes
        var sceneIndex = 0
        for (index, values) in scenes.enumerated() {
            let outputIndex = index % 2
            encoder.setComputePipelineState(scenePipeline)
            encoder.setTexture(sceneTextures[outputIndex], index: 0)
            encoder.setTexture(sceneTextures[1 - outputIndex], index: 1)
            setValues(values, encoder: encoder, index: 0)
            var accumulate: Float = index == 0 ? 0 : 1
            encoder.setBytes(&accumulate, length: MemoryLayout<Float>.size, index: 1)
            dispatch(encoder, scenePipeline, width: width, height: height)
            sceneIndex = outputIndex
        }

        // 2. Trails
        let history = historyTextures[historyIndex]
        let trailed = historyTextures[1 - historyIndex]
        encoder.setComputePipelineState(feedbackPipeline)
        encoder.setTexture(sceneTextures[sceneIndex], index: 0)
        encoder.setTexture(history, index: 1)
        encoder.setTexture(trailed, index: 2)
        setValues(frame.post, encoder: encoder, index: 0)
        var valid: Float = historyIsValid ? 1 : 0
        encoder.setBytes(&valid, length: MemoryLayout<Float>.size, index: 1)
        dispatch(encoder, feedbackPipeline, width: width, height: height)
        historyIndex = 1 - historyIndex
        historyIsValid = true

        // 3. Bloom(半分の大きさで 2 回ぼかす)
        let radius = Float(frame.post[GroundLayout.bloomRadius])
        let bloomWidth = bloomTextures[0].width, bloomHeight = bloomTextures[0].height
        encoder.setComputePipelineState(prefilterPipeline)
        encoder.setTexture(trailed, index: 0)
        encoder.setTexture(bloomTextures[0], index: 1)
        setValues(frame.post, encoder: encoder, index: 0)
        dispatch(encoder, prefilterPipeline, width: bloomWidth, height: bloomHeight)
        let scale = Float(max(width, height)) / 1920
        for pass in 0..<2 {
            let spacing = (1 + radius * 3) * scale * Float(pass + 1)
            blur(encoder, from: bloomTextures[0], to: bloomTextures[1], direction: SIMD2(1, 0), spacing: spacing)
            blur(encoder, from: bloomTextures[1], to: bloomTextures[0], direction: SIMD2(0, 1), spacing: spacing)
        }

        // 4. 仕上げ。歌詞・エフェクトを重ねるときは途中の絵に描き、重ねるたびに交互に描いて最後に target へ書く
        let overlays = effectTextures.count == 2 ? frame.overlays : []
        encoder.setComputePipelineState(compositePipeline)
        encoder.setTexture(trailed, index: 0)
        encoder.setTexture(bloomTextures[0], index: 1)
        encoder.setTexture(overlays.isEmpty ? target : effectTextures[0], index: 2)
        setValues(frame.post, encoder: encoder, index: 0)
        frameIndex += 1
        if frameIndex > 100_000 { frameIndex = 0 }
        encoder.setBytes(&frameIndex, length: MemoryLayout<Float>.size, index: 1)
        dispatch(encoder, compositePipeline, width: width, height: height)

        // 5. 歌詞トラックとエフェクトトラック(下のトラックから順に。上のトラックほど手前)
        var textIndex = 0
        for (index, overlay) in overlays.enumerated() {
            let source = effectTextures[index % 2]
            let destination = index == overlays.count - 1 ? target : effectTextures[1 - index % 2]
            switch overlay {
            case .text(let layers):
                if textRasterizers.count <= textIndex { textRasterizers.append(TextRasterizer(device: device)) }
                let text = textRasterizers[textIndex]
                textIndex += 1
                text.update(layers, width: width, height: height)
                // ガラスの屈折・すりガラス具合は、いちばん手前のガラスの文字に合わせる
                let glass = layers.last(where: { $0.text.style == .glass })?.text
                var values: [Float] = [text.hasSolid ? 1 : 0, text.hasGlass ? 1 : 0,
                                       Float(glass?.refraction ?? 0), Float(glass?.frost ?? 0)]
                encoder.setComputePipelineState(textPipeline)
                encoder.setTexture(source, index: 0)
                encoder.setTexture(destination, index: 1)
                encoder.setTexture(text.hasSolid ? text.solid : emptyTexture, index: 2)
                encoder.setTexture(text.hasGlass ? text.glass : emptyTexture, index: 3)
                encoder.setBytes(&values, length: MemoryLayout<Float>.size * values.count, index: 0)
                dispatch(encoder, textPipeline, width: width, height: height)
            case .effect(let values):
                encoder.setComputePipelineState(screenEffectPipeline)
                encoder.setTexture(source, index: 0)
                encoder.setTexture(destination, index: 1)
                values.withUnsafeBytes { bytes in
                    encoder.setBytes(bytes.baseAddress!, length: bytes.count, index: 0)
                }
                dispatch(encoder, screenEffectPipeline, width: width, height: height)
            }
        }
        encoder.endEncoding()
    }

    // MARK: - 下ごしらえ

    private func prepareTextures(width: Int, height: Int) {
        guard size.width != width || size.height != height || sceneTextures.isEmpty else { return }
        size = (width, height)
        func make(_ w: Int, _ h: Int) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(w, 1), height: max(h, 1), mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        sceneTextures = [make(width, height), make(width, height)].compactMap { $0 }
        historyTextures = [make(width, height), make(width, height)].compactMap { $0 }
        bloomTextures = [make(width / 2, height / 2), make(width / 2, height / 2)].compactMap { $0 }
        effectTextures = [make(width, height), make(width, height)].compactMap { $0 }
        historyIsValid = false
    }

    private func setValues(_ values: [Float], encoder: MTLComputeCommandEncoder, index: Int) {
        var padded = values
        if padded.count < GroundLayout.count {
            padded += [Float](repeating: 0, count: GroundLayout.count - padded.count)
        }
        padded.withUnsafeBytes { bytes in
            encoder.setBytes(bytes.baseAddress!, length: bytes.count, index: index)
        }
    }

    private func blur(_ encoder: MTLComputeCommandEncoder, from source: MTLTexture, to target: MTLTexture,
                      direction: SIMD2<Float>, spacing: Float) {
        encoder.setComputePipelineState(blurPipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(target, index: 1)
        var parameters = SIMD4<Float>(direction.x, direction.y, spacing, 0)
        encoder.setBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        dispatch(encoder, blurPipeline, width: target.width, height: target.height)
    }

    private func dispatch(_ encoder: MTLComputeCommandEncoder, _ pipeline: MTLComputePipelineState, width: Int, height: Int) {
        let threadWidth = pipeline.threadExecutionWidth
        let threadHeight = max(1, pipeline.maxTotalThreadsPerThreadgroup / threadWidth)
        encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: threadWidth, height: threadHeight, depth: 1))
    }

    enum RendererError: Error {
        case unavailable
    }
}

extension GroundEvaluator {
    /// 何も映さないシーン(真っ黒)
    static var blankScene: [Float] {
        [Float](repeating: 0, count: GroundLayout.count)
    }
}
