import AppKit
import MetalKit
import SwiftUI

/// タイムラインの再生位置の映像を MTKView に描く(メインウインドウのプレビューと Output ウインドウ)。
/// 描くたびに再生位置を進め、曲の再生位置を合わせる
struct GroundPreview: NSViewRepresentable {
    let scenes: SceneStore
    let audio: AudioTrack
    let transport: Transport
    /// 1 ピクセルを縦横何分割して描くか
    var samples = 1

    func makeCoordinator() -> PreviewCoordinator {
        PreviewCoordinator(scenes: scenes, audio: audio, transport: transport)
    }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: GroundRenderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = false
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.preferredFramesPerSecond = 60
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.samples = samples
    }
}

@MainActor
final class PreviewCoordinator: NSObject, MTKViewDelegate {
    let scenes: SceneStore
    let audio: AudioTrack
    let transport: Transport
    var samples = 1
    private let renderer = try? GroundRenderer()
    private var lastSeekCount = -1

    init(scenes: SceneStore, audio: AudioTrack, transport: Transport) {
        self.scenes = scenes
        self.audio = audio
        self.transport = transport
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let length = scenes.seconds(atBeat: scenes.totalBeats(songDuration: audio.duration))
        transport.tick(length: length)
        audio.sync(transport: transport)
        guard let renderer, let drawable = view.currentDrawable,
              let commandBuffer = renderer.queue.makeCommandBuffer() else { return }
        if transport.seekCount != lastSeekCount {
            lastSeekCount = transport.seekCount
            renderer.resetHistory()
        }
        let frame = scenes.frame(atSeconds: transport.seconds, audio: audio, samples: samples)
        renderer.encode(frame, into: drawable.texture, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

/// プリセットの見本の絵(はじめて表示するときに 1 回だけ描く)
@MainActor
@Observable
final class PresetThumbnails {
    static let shared = PresetThumbnails()

    private(set) var images: [String: NSImage] = [:]
    @ObservationIgnored private var renderer: GroundRenderer?
    @ObservationIgnored private var texture: MTLTexture?

    func image(for preset: ScenePreset) -> NSImage? {
        images[preset.name]
    }

    /// まだ描いていなければ描く(画面の .task から呼ぶ)
    func prepare(_ preset: ScenePreset) {
        guard images[preset.name] == nil else { return }
        render(preset)
    }

    private func render(_ preset: ScenePreset) {
        let width = 320, height = 180
        if renderer == nil { renderer = try? GroundRenderer() }
        if texture == nil, let device = GroundRenderer.device {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .shared
            texture = device.makeTexture(descriptor: descriptor)
        }
        guard let renderer, let texture, let commandBuffer = renderer.queue.makeCommandBuffer() else { return }
        renderer.resetHistory()
        let levels = ReactionLevels(values: [.level: 0.6, .bass: 0.6, .mid: 0.5, .high: 0.4, .beat: 0.3, .bar: 0.3, .barRamp: 0.3])
        let frame = GroundEvaluator.frame(for: preset.patch, seconds: 6, beat: 12.3, samples: 2, levels: levels)
        renderer.encode(frame, into: texture, commandBuffer: commandBuffer)
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(&pixels, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        images[preset.name] = NSImage(cgImage: image, size: NSSize(width: width / 2, height: height / 2))
    }
}
