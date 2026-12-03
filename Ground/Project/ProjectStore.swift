import AppKit
import Observation

/// 開いているプロジェクトファイルと、保存・読み込み・最近使ったファイルの操作
@MainActor
@Observable
final class ProjectStore {
    let timeline: TimelineStore
    let transport: TransportState
    let audio: AudioTrack

    private(set) var fileURL: URL?
    /// 最近開いた・保存したファイル(新しい順)
    private(set) var recentURLs: [URL] = []
    var errorMessage: String?
    /// 書き出しのシートを開いている
    var isExporting = false
    /// ウインドウを閉じるときに保存の確認が済んだ(アプリの終了時に再び聞かない)
    @ObservationIgnored var isCloseConfirmed = false

    // MARK: 取り消し・やり直し
    private(set) var canUndo = false
    private(set) var canRedo = false
    @ObservationIgnored private var undoStack: [ProjectFile] = []
    @ObservationIgnored private var redoStack: [ProjectFile] = []
    /// 取り消しの 1 段として最後に記録した内容
    @ObservationIgnored private var lastRecorded: ProjectFile?
    private static let undoLimit = 100

    /// 最後に保存・読み込みした時点の内容。今の内容と違えば未保存の変更がある
    @ObservationIgnored private var savedSnapshot: ProjectFile?
    /// 最近使ったファイルから開いたときの、ファイルへのアクセス権
    @ObservationIgnored private var accessedURL: URL?

    private static let recentKey = "recentProjectBookmarks"
    private static let recentLimit = 10

    init(timeline: TimelineStore, transport: TransportState, audio: AudioTrack) {
        self.timeline = timeline
        self.transport = transport
        self.audio = audio
        savedSnapshot = snapshot()
        lastRecorded = savedSnapshot
        recentURLs = Self.loadRecentBookmarks().map(\.url)
    }

    /// ウインドウのタイトルに出す名前
    var displayName: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    var hasUnsavedChanges: Bool {
        snapshot() != savedSnapshot
    }

    // MARK: - メニューの操作

    func newProject() {
        guard confirmDiscardChanges() else { return }
        apply(ProjectFile.empty)
        setFileURL(nil)
    }

    func open() {
        guard confirmDiscardChanges() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [ProjectFile.contentType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(from: url)
    }

    /// Finder から開いたファイル・最近使ったファイル
    func open(url: URL) {
        guard url != fileURL || hasUnsavedChanges else { return }
        guard confirmDiscardChanges() else { return }
        load(from: url)
    }

    /// 保存できたら true。保存先の選択をキャンセルしたときは false
    @discardableResult
    func save() -> Bool {
        if let fileURL { return write(to: fileURL) }
        return saveAs()
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [ProjectFile.contentType]
        panel.nameFieldStringValue = displayName + "." + ProjectFile.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return write(to: url)
    }

    func clearRecent() {
        UserDefaults.standard.removeObject(forKey: Self.recentKey)
        recentURLs = []
    }

    /// 未保存の変更があれば保存するか確認する。続けてよければ true
    func confirmDiscardChanges() -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes made to “\(displayName)”?"
        alert.informativeText = "Your changes will be lost if you don’t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let dontSave = alert.addButton(withTitle: "Don’t Save")
        dontSave.hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    // MARK: - ファイル

    private func load(from url: URL) {
        let bookmarked = Self.loadRecentBookmarks().first { $0.url == url }
        let resolvedURL = bookmarked?.resolved ?? url
        let accessing = resolvedURL.startAccessingSecurityScopedResource()
        do {
            let file = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: resolvedURL))
            guard file.version <= ProjectFile.currentVersion else { throw ProjectFileError.newerVersion(file.version) }
            apply(file)
            setFileURL(resolvedURL, accessing: accessing)
            addRecent(resolvedURL)
        } catch {
            if accessing { resolvedURL.stopAccessingSecurityScopedResource() }
            errorMessage = "Could not open “\(url.lastPathComponent)”. \(error.localizedDescription)"
        }
    }

    private func write(to url: URL) -> Bool {
        let file = snapshot()
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(file).write(to: url, options: .atomic)
            if url != fileURL { setFileURL(url) }
            savedSnapshot = file
            addRecent(url)
            return true
        } catch {
            errorMessage = "Could not save the project. \(error.localizedDescription)"
            return false
        }
    }

    private func setFileURL(_ url: URL?, accessing: Bool = false) {
        if let accessedURL, accessedURL != url { accessedURL.stopAccessingSecurityScopedResource() }
        accessedURL = accessing ? url : nil
        fileURL = url
    }

    /// 今の内容を保存用の形にまとめる
    private func snapshot() -> ProjectFile {
        ProjectFile(
            bpm: transport.bpm,
            beatsPerBar: transport.beatsPerBar,
            beatUnit: transport.beatUnit,
            isCycleEnabled: transport.isCycleEnabled,
            cycleStartBeat: transport.cycleStartBeat,
            cycleEndBeat: transport.cycleEndBeat,
            tracks: timeline.tracks,
            tempoPoints: transport.tempoPoints,
            flashPoints: transport.flashPoints,
            flashMode: transport.flashMode,
            flashStrength: transport.flashStrength,
            audio: audio.reference,
            barCount: transport.barCount
        )
    }

    private func apply(_ file: ProjectFile) {
        transport.stop()
        timeline.load(tracks: file.tracks)
        transport.bpm = file.bpm
        transport.tempoPoints = file.tempoPoints
        transport.flashPoints = file.flashPoints
        transport.flashMode = file.flashMode
        transport.flashStrength = file.flashStrength
        audio.apply(file.audio)
        transport.beatsPerBar = file.beatsPerBar
        transport.beatUnit = file.beatUnit
        transport.isCycleEnabled = file.isCycleEnabled
        transport.cycleStartBeat = file.cycleStartBeat
        transport.cycleEndBeat = file.cycleEndBeat
        transport.setBarCount(file.barCount)
        transport.positionInBeats = 0
        savedSnapshot = snapshot()
        lastRecorded = savedSnapshot
        undoStack = []
        redoStack = []
        updateUndoState()
    }

    // MARK: - 取り消し・やり直し

    /// 内容の変化を定期的に見て、取り消しの段として記録する。
    /// ドラッグ中(マウスボタンを押している間)は記録せず、離したときに 1 段にまとめる
    func trackChanges() async {
        while !Task.isCancelled {
            if NSEvent.pressedMouseButtons == 0 { recordChange() }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    func undo() {
        recordChange()
        guard let previous = undoStack.popLast(), let current = lastRecorded else { return }
        redoStack.append(current)
        restore(previous)
    }

    func redo() {
        recordChange()
        guard let next = redoStack.popLast(), let current = lastRecorded else { return }
        undoStack.append(current)
        restore(next)
    }

    private func recordChange() {
        let current = snapshot()
        guard let lastRecorded, current != lastRecorded else { return }
        undoStack.append(lastRecorded)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst(undoStack.count - Self.undoLimit) }
        redoStack = []
        self.lastRecorded = current
        updateUndoState()
    }

    /// 再生や再生ヘッドの位置は変えずに、内容だけを戻す
    private func restore(_ file: ProjectFile) {
        timeline.restore(tracks: file.tracks)
        transport.bpm = file.bpm
        transport.tempoPoints = file.tempoPoints
        transport.flashPoints = file.flashPoints
        transport.flashMode = file.flashMode
        transport.flashStrength = file.flashStrength
        transport.beatsPerBar = file.beatsPerBar
        transport.beatUnit = file.beatUnit
        transport.isCycleEnabled = file.isCycleEnabled
        transport.cycleStartBeat = file.cycleStartBeat
        transport.cycleEndBeat = file.cycleEndBeat
        transport.setBarCount(file.barCount)
        if let reference = file.audio, reference.path == audio.reference?.path {
            // 同じ曲なら読み込み直さず、頭合わせと音量だけ戻す
            audio.offsetSeconds = reference.offsetSeconds
            audio.volume = reference.volume
            audio.isMuted = reference.isMuted
        } else if file.audio != audio.reference {
            audio.apply(file.audio)
        }
        lastRecorded = snapshot()
        updateUndoState()
    }

    private func updateUndoState() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: - 最近使ったファイル

    /// サンドボックスでも次回起動後に開けるよう、セキュリティスコープ付きのブックマークで覚える
    private func addRecent(_ url: URL) {
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var bookmarks = UserDefaults.standard.array(forKey: Self.recentKey) as? [Data] ?? []
        bookmarks.removeAll { Self.resolve($0)?.standardizedFileURL == url.standardizedFileURL }
        bookmarks.insert(data, at: 0)
        bookmarks = Array(bookmarks.prefix(Self.recentLimit))
        UserDefaults.standard.set(bookmarks, forKey: Self.recentKey)
        recentURLs = Self.loadRecentBookmarks().map(\.url)
    }

    private static func loadRecentBookmarks() -> [(url: URL, resolved: URL)] {
        let bookmarks = UserDefaults.standard.array(forKey: recentKey) as? [Data] ?? []
        return bookmarks.compactMap { data in resolve(data).map { (url: $0, resolved: $0) } }
    }

    private static func resolve(_ data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}
