import SwiftUI

/// File メニューの New / Open / Open Recent / Save
struct ProjectCommands: Commands {
    let project: ProjectStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project") { project.newProject() }
                .keyboardShortcut("n")
            Button("Open…") { project.open() }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(project.recentURLs, id: \.self) { url in
                    Button(url.deletingPathExtension().lastPathComponent) { project.open(url: url) }
                }
                if !project.recentURLs.isEmpty { Divider() }
                Button("Clear Menu") { project.clearRecent() }
                    .disabled(project.recentURLs.isEmpty)
            }
            Divider()
            Button("Import Audio…") { project.audio.chooseFile() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Export Movie…") { project.isExporting = true }
                .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(after: .undoRedo) {
            Divider()
            Button("Undo Edit") { project.undo() }
                .disabled(!project.canUndo)
            Button("Redo Edit") { project.redo() }
                .disabled(!project.canRedo)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { project.save() }
                .keyboardShortcut("s")
            Button("Save As…") { project.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
    }
}
