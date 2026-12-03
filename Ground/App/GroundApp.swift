import SwiftUI

@main
struct GroundApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var timeline: TimelineStore { appDelegate.timeline }
    private var transport: TransportState { appDelegate.transport }
    private var audio: AudioTrack { appDelegate.audio }
    private var project: ProjectStore { appDelegate.project }

    var body: some Scene {
        // プロジェクトは 1 つだけなので、タイムラインのウインドウも 1 つにする(Tidy TL と同じ)
        Window("Ground", id: WindowID.timeline) {
            TimelineWindow(transport: transport)
                .environment(timeline)
                .environment(project)
                .environment(audio)
        }
        .commands {
            ProjectCommands(project: project)
        }
        .defaultSize(width: 1440, height: 900)
        // 標準のタイトルは左寄せになるため隠し、TimelineWindow のツールバー中央に表示する
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))

        // 本番の出力(2 台目のディスプレイやプロジェクターでフルスクリーンにする)
        Window("Output", id: WindowID.output) {
            OutputWindow()
                .environment(timeline)
                .environment(transport)
                .environment(audio)
        }
        .defaultSize(width: 960, height: 540)
        .windowStyle(.hiddenTitleBar)
    }
}

/// アプリ内の各ウインドウの識別子
enum WindowID {
    static let timeline = "timeline"
    static let output = "output"
}
