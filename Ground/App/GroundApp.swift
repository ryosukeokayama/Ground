import SwiftUI

@main
struct GroundApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var scenes: SceneStore { appDelegate.scenes }
    private var audio: AudioTrack { appDelegate.audio }
    private var transport: Transport { appDelegate.transport }
    private var project: ProjectStore { appDelegate.project }

    var body: some Scene {
        // プロジェクトは 1 つだけなので、メインのウインドウも 1 つにする
        Window("Ground", id: WindowID.main) {
            MainWindow()
                .environment(scenes)
                .environment(audio)
                .environment(transport)
                .environment(project)
                .preferredColorScheme(.dark)
        }
        .commands {
            ProjectCommands(project: project)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))

        // 本番の出力(2 台目のディスプレイやプロジェクターでフルスクリーンにする)
        Window("Output", id: WindowID.output) {
            OutputWindow()
                .environment(scenes)
                .environment(audio)
                .environment(transport)
        }
        .defaultSize(width: 960, height: 540)
        .windowStyle(.hiddenTitleBar)
    }
}

/// アプリ内の各ウインドウの識別子
enum WindowID {
    static let main = "main"
    static let output = "output"
}
