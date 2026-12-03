import AppKit
import SwiftUI

/// タイムラインのウインドウを閉じる前に未保存の変更を確認し、閉じるボタンに編集中の印(点)を出す。
/// プロジェクトはこのウインドウ 1 つなので、閉じたらアプリも終了する。
/// SwiftUI が持つウインドウのデリゲートはそのまま使い、windowShouldClose だけを横から受け取る
struct WindowCloseGuard: NSViewRepresentable {
    var project: ProjectStore

    func makeCoordinator() -> Coordinator { Coordinator(project: project) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        // ウインドウに入った後でないとデリゲートを差し替えられない
        DispatchQueue.main.async { [weak view] in
            MainActor.assumeIsolated {
                guard let window = view?.window else { return }
                context.coordinator.attach(to: window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.project = project
        nsView.window?.isDocumentEdited = project.hasUnsavedChanges
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        var project: ProjectStore
        private var original: NSWindowDelegate?

        init(project: ProjectStore) {
            self.project = project
        }

        func attach(to window: NSWindow) {
            guard window.delegate !== self else { return }
            original = window.delegate
            window.delegate = self
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard project.confirmDiscardChanges() else { return false }
            guard original?.windowShouldClose?(sender) ?? true else { return false }
            // 確認は済んだので、終了時にもう一度聞かない
            project.isCloseConfirmed = true
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return true
        }

        // それ以外の通知は SwiftUI のデリゲートに渡す
        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            original?.responds(to: aSelector) == true ? original : super.forwardingTarget(for: aSelector)
        }
    }
}
