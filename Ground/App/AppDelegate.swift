import AppKit

/// アプリ全体で 1 つのプロジェクトを持つ。終了時の保存確認と Finder からのファイルの受け取りもここで行う
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let scenes = SceneStore()
    let audio = AudioTrack()
    let transport = Transport()
    lazy var project = ProjectStore(scenes: scenes, audio: audio, transport: transport)
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Space で再生・停止(文字を入力しているときは入力を優先する)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad])
            if event.keyCode == 49, modifiers.isEmpty, !(NSApp.keyWindow?.firstResponder is NSText) {
                transport.toggle()
                return nil
            }
            return event
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        project.confirmDiscardChanges() ? .terminateNow : .terminateCancel
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first(where: { $0.pathExtension == ProjectFile.fileExtension }) {
            guard project.confirmDiscardChanges() else { return }
            project.open(url: url)
        }
    }
}
