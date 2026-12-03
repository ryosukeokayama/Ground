import AppKit

/// アプリ全体で 1 つのプロジェクトを持つ。終了時の保存確認と Finder からのファイルの受け取りもここで行う
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let timeline: TimelineStore = {
        let timeline = TimelineStore()
        timeline.load(tracks: TimelineStore.defaultTracks)
        return timeline
    }()
    let transport = TransportState()
    let audio = AudioTrack()
    lazy var project = ProjectStore(timeline: timeline, transport: transport, audio: audio)

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if project.isCloseConfirmed { return .terminateNow }
        return project.confirmDiscardChanges() ? .terminateNow : .terminateCancel
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first(where: { $0.pathExtension == ProjectFile.fileExtension }) {
            project.open(url: url)
        }
    }
}
