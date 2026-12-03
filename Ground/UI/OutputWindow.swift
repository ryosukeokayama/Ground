import AppKit
import SwiftUI

/// 本番の出力。ダブルクリックでフルスクリーン(2 台目のディスプレイやプロジェクターへ持っていく)
struct OutputWindow: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(AudioTrack.self) private var audio
    @Environment(Transport.self) private var transport

    var body: some View {
        GroundPreview(scenes: scenes, audio: audio, transport: transport, samples: 2)
            .background(.black)
            .ignoresSafeArea()
            .onTapGesture(count: 2) {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            .help("Double-click to toggle full screen")
    }
}
