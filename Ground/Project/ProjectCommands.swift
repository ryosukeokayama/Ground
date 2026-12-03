import SwiftUI

/// File メニュー(新規・開く・保存)と再生
struct ProjectCommands: Commands {
    let project: ProjectStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project") { project.newProject() }
                .keyboardShortcut("n")
            Button("Open…") { project.open() }
                .keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { project.save() }
                .keyboardShortcut("s")
            Button("Save As…") { project.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandMenu("Playback") {
            // Space は AppDelegate で受ける(文字の入力中は奪わない)
            Button("Play / Pause (Space)") { project.transport.toggle() }
            Button("Go to Start") { project.transport.seek(to: 0) }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
            Button("Import Song…") { project.audio.chooseFile() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
    }
}
