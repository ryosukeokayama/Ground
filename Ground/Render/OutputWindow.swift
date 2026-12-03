import AppKit
import SwiftUI

/// 本番の出力。ダブルクリックでフルスクリーン(2 台目のディスプレイやプロジェクターへ持っていく)
struct OutputWindow: View {
    @Environment(TimelineStore.self) private var timeline
    @Environment(TransportState.self) private var transport
    @Environment(AudioTrack.self) private var audio

    var body: some View {
        GroundPreview(timeline: timeline, transport: transport, audio: audio, samples: 2)
            .background(.black)
            .ignoresSafeArea()
            .onTapGesture(count: 2) {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            .help("Double-click to toggle full screen")
    }
}
