import AppKit
import MetalKit
import SwiftUI

/// 再生ヘッドの位置の映像を MTKView に描く(メインウインドウのプレビューと Output ウインドウ)
struct GroundPreview: NSViewRepresentable {
    let timeline: TimelineStore
    let transport: TransportState
    let audio: AudioTrack
    /// 1 ピクセルを縦横何分割して描くか
    var samples = 1

    func makeCoordinator() -> PreviewCoordinator {
        PreviewCoordinator(timeline: timeline, transport: transport, audio: audio)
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
    let timeline: TimelineStore
    let transport: TransportState
    let audio: AudioTrack
    var samples = 1
    private let renderer = try? GroundRenderer()
    private var lastBeat: Double?

    init(timeline: TimelineStore, transport: TransportState, audio: AudioTrack) {
        self.timeline = timeline
        self.transport = transport
        self.audio = audio
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let renderer, let drawable = view.currentDrawable,
              let commandBuffer = renderer.queue.makeCommandBuffer() else { return }
        let beat = transport.positionInBeats
        // 戻ったとき・飛んだときは Trails の残像を捨てる
        if let lastBeat, beat < lastBeat || beat - lastBeat > 1 { renderer.resetHistory() }
        lastBeat = beat
        let frame = TimelineFrames.frame(tracks: timeline.tracks, transport: transport, audio: audio, beat: beat, samples: samples)
        renderer.encode(frame, into: drawable.texture, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
