import AppKit
import Observation

/// プロジェクトファイルの新規・開く・保存。アプリ全体で 1 つ
@MainActor
@Observable
final class ProjectStore {
    let scenes: SceneStore
    let audio: AudioTrack
    let transport: Transport

    private(set) var fileURL: URL?
    var errorMessage: String?
    /// 最後に保存・読み込みした内容(変更があるかどうかの比較用)
    @ObservationIgnored private var savedSnapshot: ProjectFile?

    init(scenes: SceneStore, audio: AudioTrack, transport: Transport) {
        self.scenes = scenes
        self.audio = audio
        self.transport = transport
        savedSnapshot = snapshot()
    }

    var title: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    var hasUnsavedChanges: Bool {
        snapshot() != savedSnapshot
    }

    func snapshot() -> ProjectFile {
        ProjectFile(bpm: scenes.bpm, beatsPerBar: scenes.beatsPerBar, downbeatSeconds: scenes.downbeatSeconds,
                    barCount: scenes.barCount, clips: scenes.clips, audio: audio.reference)
    }

    // MARK: - コマンド

    func newProject() {
        guard confirmDiscardChanges() else { return }
        transport.pause()
        transport.seek(to: 0)
        scenes.reset()
        audio.apply(nil)
        fileURL = nil
        savedSnapshot = snapshot()
    }

    func open() {
        guard confirmDiscardChanges() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [ProjectFile.contentType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url: url)
    }

    func open(url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let file = try JSONDecoder().decode(ProjectFile.self, from: data)
            if file.version > ProjectFile.currentVersion { throw ProjectFileError.newerVersion(file.version) }
            transport.pause()
            transport.seek(to: 0)
            scenes.bpm = file.bpm
            scenes.beatsPerBar = file.beatsPerBar
            scenes.downbeatSeconds = file.downbeatSeconds
            scenes.barCount = file.barCount
            scenes.clips = file.clips.sorted { $0.startBeat < $1.startBeat }
            scenes.selectedClipID = scenes.clips.first?.id
            scenes.resetChangeCount()
            audio.apply(file.audio)
            fileURL = url
            savedSnapshot = snapshot()
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            errorMessage = "Could not open “\(url.lastPathComponent)”. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func save() -> Bool {
        guard let fileURL else { return saveAs() }
        return write(to: fileURL)
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [ProjectFile.contentType]
        panel.nameFieldStringValue = "\(title).\(ProjectFile.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return write(to: url)
    }

    private func write(to url: URL) -> Bool {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let file = snapshot()
            try encoder.encode(file).write(to: url, options: .atomic)
            fileURL = url
            savedSnapshot = file
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            return true
        } catch {
            errorMessage = "Could not save the project. \(error.localizedDescription)"
            return false
        }
    }

    /// 保存していない変更があれば確認する。続けてよければ true
    func confirmDiscardChanges() -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to “\(title)”?"
        alert.informativeText = "Your changes will be lost if you don’t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don’t Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
}
