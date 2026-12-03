import Foundation
import Observation
import SwiftUI

/// タイムラインのトラックとリージョンを保持する(Tidy TL の TimelineStore から灯体まわりを除いたもの)
@MainActor
@Observable
final class TimelineStore {
    var tracks: [Track] = []
    /// 選択中のリージョン(Shift か ⌘ を押しながらクリックで複数選択)
    var selectedRegionIDs: Set<Region.ID> = []
    /// 最後にクリックしたレーン。1 つのレーンからコピーしたリージョンはここに貼り付ける
    var targetLaneID: Lane.ID?
    /// コピーしたリージョンと元のレーン
    private(set) var clipboard: [(laneID: Lane.ID, region: Region)] = []
    /// 編集ポップオーバーを開いているリージョン
    var editingRegionID: Region.ID?
    /// 歌詞をまとめて入れるシートを開いている歌詞トラック
    var lyricsSheetTrackID: Track.ID?

    @ObservationIgnored private var nextSerial = 1

    /// 新しく打つオートメーションの点のつなぎ方
    var defaultCurve: AutomationCurve = .linear
    /// 映像レーンの明るさのオートメーションを編集する(Tidy TL の Edit Automation と同じ)
    var showsAutomation = false

    // MARK: オートメーションの点の選択
    /// 点を選択・貼り付けする線(最後にクリックした線)
    private(set) var pointTarget: AutomationTarget?
    var selectedPointIDs: Set<AutomationPoint.ID> = []
    private var pointClipboard: (target: AutomationTarget, points: [AutomationPoint])?
    /// 最後にコピーしたのがオートメーションの点か
    private var copiedPoints = false

    /// プロジェクトを開いたとき・新規作成したときに中身を入れ替える
    func load(tracks: [Track]) {
        self.tracks = tracks
        selectedRegionIDs = []
        editingRegionID = nil
        clipboard = []
        let serials = tracks.flatMap { $0.lanes.flatMap { $0.regions.map(\.serial) } }
        nextSerial = (serials.max() ?? 0) + 1
    }

    /// 取り消し・やり直しで中身を戻す。選択とコピーした内容はできるだけ残す
    func restore(tracks: [Track]) {
        self.tracks = tracks
        let existing = Set(tracks.flatMap { $0.lanes.flatMap { $0.regions.map(\.id) } })
        selectedRegionIDs = selectedRegionIDs.intersection(existing)
        if let editingRegionID, !existing.contains(editingRegionID) { self.editingRegionID = nil }
        let serials = tracks.flatMap { $0.lanes.flatMap { $0.regions.map(\.serial) } }
        nextSerial = max(nextSerial, (serials.max() ?? 0) + 1)
    }

    // MARK: - トラック

    /// トラックを足す。重ねる順は下のトラックから上へ(上のトラックほど手前)なので、
    /// 新しいトラックは above のすぐ上、なければいちばん上に入れる
    @discardableResult
    func addTrack(kind: LaneKind, name: String? = nil, above anchor: Track.ID? = nil) -> Track.ID {
        let count = tracks.filter { $0.kind == kind }.count + 1
        let track = Track(name: name ?? "\(kind.title) \(count)", lanes: [Lane(kind: kind)])
        let index = anchor.flatMap { id in tracks.firstIndex { $0.id == id } } ?? 0
        tracks.insert(track, at: index)
        return track.id
    }

    /// 新規プロジェクトのトラック(上から 歌詞 1 本・映像 1 本。映像がいちばん下)
    static var defaultTracks: [Track] {
        [Track(name: "Lyrics 1", lanes: [Lane(kind: .text)]), Track(name: "Visual 1", lanes: [Lane(kind: .visual)])]
    }

    func renameTrack(_ id: Track.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[index].name = trimmed
    }

    /// トラックを target の位置へ動かす(target が nil なら末尾へ)
    func moveTrack(_ id: UUID, before target: UUID?) {
        guard id != target, let from = tracks.firstIndex(where: { $0.id == id }) else { return }
        let track = tracks.remove(at: from)
        let to = target.flatMap { t in tracks.firstIndex { $0.id == t } } ?? tracks.endIndex
        tracks.insert(track, at: to)
    }

    /// 1 つ上(-1)・下(+1)へ動かす
    func moveTrack(_ id: UUID, by offset: Int) {
        guard let from = tracks.firstIndex(where: { $0.id == id }), tracks.indices.contains(from + offset) else { return }
        tracks.swapAt(from, from + offset)
    }

    func canMoveTrack(_ id: UUID, by offset: Int) -> Bool {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return false }
        return tracks.indices.contains(index + offset)
    }

    func removeTrack(_ id: Track.ID) {
        tracks.removeAll { $0.id == id }
    }

    func toggleExpanded(_ id: Track.ID) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[index].isExpanded.toggle()
    }

    /// 表示する行
    var rows: [TimelineRow] {
        tracks.map { .track($0, isNested: false) }
    }

    /// 歌詞を 1 行ずつリージョンにして、beat から順に並べる(空行は飛ばす)
    func addLyricLines(_ lines: [String], trackID: Track.ID, startBeat: Double, lengthBeats: Double, style: LyricText) {
        guard let t = tracks.firstIndex(where: { $0.id == trackID }), let l = tracks[t].lanes.indices.first else { return }
        var beat = max(0, startBeat)
        var added: Set<Region.ID> = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            var text = style
            text.text = trimmed
            let region = Region(startBeat: beat, lengthBeats: lengthBeats, value: .text(text), serial: takeSerial())
            tracks[t].lanes[l].regions.append(region)
            added.insert(region.id)
            beat += lengthBeats
        }
        if !added.isEmpty { selectedRegionIDs = added }
    }

    // MARK: - リージョン

    @discardableResult
    func addRegion(trackID: Track.ID, laneID: Lane.ID, startBeat: Double, lengthBeats: Double) -> Region.ID? {
        guard let t = tracks.firstIndex(where: { $0.id == trackID }),
              let l = tracks[t].lanes.firstIndex(where: { $0.id == laneID }) else { return nil }
        let region = Region(
            startBeat: max(0, startBeat),
            lengthBeats: lengthBeats,
            value: .defaultValue(for: tracks[t].lanes[l].kind),
            serial: takeSerial()
        )
        tracks[t].lanes[l].regions.append(region)
        selectedRegionIDs = [region.id]
        targetLaneID = laneID
        return region.id
    }

    func region(_ id: Region.ID) -> Region? {
        locate(id).map { tracks[$0.track].lanes[$0.lane].regions[$0.region] }
    }

    func updateRegion(_ id: Region.ID, _ change: (inout Region) -> Void) {
        guard let path = locate(id) else { return }
        change(&tracks[path.track].lanes[path.lane].regions[path.region])
    }

    func deleteRegion(_ id: Region.ID) {
        guard let path = locate(id) else { return }
        tracks[path.track].lanes[path.lane].regions.remove(at: path.region)
        selectedRegionIDs.remove(id)
        if editingRegionID == id { editingRegionID = nil }
    }

    func deleteSelectedRegions() {
        for id in selectedRegionIDs { deleteRegion(id) }
    }

    // MARK: - 選択

    func isSelected(_ id: Region.ID) -> Bool { selectedRegionIDs.contains(id) }

    /// extending が true なら選択に足す・外す
    func select(_ id: Region.ID, extending: Bool = false) {
        selectedPointIDs = []
        if extending {
            if selectedRegionIDs.contains(id) { selectedRegionIDs.remove(id) } else { selectedRegionIDs.insert(id) }
        } else {
            selectedRegionIDs = [id]
        }
        if let path = locate(id) { targetLaneID = tracks[path.track].lanes[path.lane].id }
    }

    func selectAll() {
        selectedRegionIDs = Set(tracks.flatMap { $0.lanes.flatMap { $0.regions.map(\.id) } })
    }

    var selectedRegions: [(laneID: Lane.ID, region: Region)] {
        selectedRegionIDs.compactMap { id in
            locate(id).map { path in
                (laneID: tracks[path.track].lanes[path.lane].id, region: tracks[path.track].lanes[path.lane].regions[path.region])
            }
        }
        .sorted { $0.region.serial < $1.region.serial }
    }

    /// 選択中のリージョン全体の範囲(拍)
    var selectionRange: ClosedRange<Double>? {
        let regions = selectedRegions.map(\.region)
        guard let start = regions.map(\.startBeat).min(), let end = regions.map(\.endBeat).max() else { return nil }
        return start...end
    }

    // MARK: - コピー・ペースト

    var canPaste: Bool { !clipboard.isEmpty }

    func copySelection() {
        let selected = selectedRegions
        guard !selected.isEmpty else { return }
        clipboard = selected
        copiedPoints = false
    }

    // MARK: - オートメーションの点

    /// 線をクリックしたとき。別の線に移ったら点の選択を外す
    func focusAutomation(_ target: AutomationTarget) {
        if pointTarget != target { selectedPointIDs = [] }
        pointTarget = target
        selectedRegionIDs = []
    }

    func selectPoints(_ ids: Set<AutomationPoint.ID>, in target: AutomationTarget) {
        focusAutomation(target)
        selectedPointIDs = ids
    }

    func isPointSelected(_ id: AutomationPoint.ID, in target: AutomationTarget) -> Bool {
        pointTarget == target && selectedPointIDs.contains(id)
    }

    func points(for target: AutomationTarget, transport: TransportState) -> [AutomationPoint] {
        switch target {
        case .tempo: transport.tempoPoints
        case .brightness(let laneID): lanePath(laneID).map { tracks[$0.0].lanes[$0.1].automation } ?? []
        }
    }

    func setPoints(_ points: [AutomationPoint], for target: AutomationTarget, transport: TransportState) {
        switch target {
        case .tempo: transport.tempoPoints = points.sortedByBeat
        case .brightness(let laneID): setAutomation(points, laneID: laneID)
        }
    }

    /// 映像レーンの明るさのオートメーションを置き換える
    func setAutomation(_ points: [AutomationPoint], laneID: Lane.ID) {
        guard let path = lanePath(laneID) else { return }
        let (t, l) = path
        tracks[t].lanes[l].automation = points.sortedByBeat.map { point in
            var point = point
            point.value = min(max(point.value, Lane.brightnessRange.lowerBound), Lane.brightnessRange.upperBound)
            return point
        }
    }

    /// ⌘C。点を選んでいれば点を、そうでなければリージョンをコピーする
    func copy(transport: TransportState) {
        guard let target = pointTarget, !selectedPointIDs.isEmpty else { copySelection(); return }
        let points = points(for: target, transport: transport).filter { selectedPointIDs.contains($0.id) }
        guard !points.isEmpty else { return }
        pointClipboard = (target, points)
        copiedPoints = true
    }

    func cut(transport: TransportState) {
        copy(transport: transport)
        deleteSelection(transport: transport)
    }

    /// ⌘V。最後にコピーしたものを再生ヘッドの位置に貼り付ける。
    /// 点は最後にクリックした線へ貼り付け、貼り付ける範囲にあった点は置き換える(同じ種類の線の間だけ)
    func paste(transport: TransportState) {
        let beat = transport.positionInBeats
        guard copiedPoints else { paste(at: beat); return }
        guard let clipboard = pointClipboard, let target = pointTarget, clipboard.target == target,
              let first = clipboard.points.map(\.beat).min(), let last = clipboard.points.map(\.beat).max() else { return }
        let end = beat + (last - first)
        var points = points(for: target, transport: transport).filter { $0.beat < beat || $0.beat > end }
        var pasted: Set<AutomationPoint.ID> = []
        for point in clipboard.points {
            var copy = point
            copy.id = UUID()
            copy.beat = beat + (point.beat - first)
            points.append(copy)
            pasted.insert(copy.id)
        }
        setPoints(points, for: target, transport: transport)
        selectedPointIDs = pasted
    }

    /// Delete。選んだ点、なければ選んだリージョンを消す。消したものがあれば true
    @discardableResult
    func deleteSelection(transport: TransportState) -> Bool {
        if let target = pointTarget, !selectedPointIDs.isEmpty {
            setPoints(points(for: target, transport: transport).filter { !selectedPointIDs.contains($0.id) }, for: target, transport: transport)
            selectedPointIDs = []
            return true
        }
        guard !selectedRegionIDs.isEmpty else { return false }
        deleteSelectedRegions()
        return true
    }

    func cutSelection() {
        copySelection()
        deleteSelectedRegions()
    }

    /// コピーしたリージョンを、先頭が beat に来るよう貼り付ける。
    /// 1 つのレーンからコピーしたときは最後にクリックした同じ種類のレーンへ、複数のレーンからのときは元のレーンへ置く
    func paste(at beat: Double) {
        place(clipboard, at: beat, retarget: true)
    }

    /// 選択中のリージョンを、すぐ後ろに複製する
    func duplicateSelection() {
        guard let range = selectionRange else { return }
        place(selectedRegions, at: range.upperBound, retarget: false)
    }

    private func place(_ entries: [(laneID: Lane.ID, region: Region)], at beat: Double, retarget: Bool) {
        guard let origin = entries.map(\.region.startBeat).min() else { return }
        let sourceLanes = Set(entries.map(\.laneID))
        var target: Lane.ID?
        if retarget, sourceLanes.count == 1, let targetLaneID, let source = sourceLanes.first,
           laneKind(targetLaneID) == laneKind(source) {
            target = targetLaneID
        }
        var pasted: Set<Region.ID> = []
        for entry in entries.sorted(by: { $0.region.serial < $1.region.serial }) {
            let laneID = target ?? entry.laneID
            guard let path = lanePath(laneID) else { continue }
            let (t, l) = path
            var region = entry.region
            region.id = UUID()
            region.startBeat = max(0, beat + entry.region.startBeat - origin)
            region.serial = takeSerial()
            tracks[t].lanes[l].regions.append(region)
            pasted.insert(region.id)
        }
        if !pasted.isEmpty { selectedRegionIDs = pasted }
    }

    private func laneKind(_ laneID: Lane.ID) -> LaneKind? {
        lanePath(laneID).map { tracks[$0.0].lanes[$0.1].kind }
    }

    private func lanePath(_ laneID: Lane.ID) -> (Int, Int)? {
        for t in tracks.indices {
            if let l = tracks[t].lanes.firstIndex(where: { $0.id == laneID }) { return (t, l) }
        }
        return nil
    }

    /// リージョンをフォームから編集するための Binding。各項目は `binding.colorHex` のように取り出す
    func regionBinding(_ id: Region.ID) -> Binding<Region> {
        let placeholder = Region(startBeat: 0, lengthBeats: 1, value: .visual(GroundPatch()), serial: 0)
        return Binding(
            get: { MainActor.assumeIsolated { self.region(id) ?? placeholder } },
            set: { newValue in MainActor.assumeIsolated { self.updateRegion(id) { $0 = newValue } } }
        )
    }

    /// 再生ヘッド位置で有効なリージョン(重なっている場合は後から置いた方)
    static func activeRegion(in lane: Lane, at beat: Double) -> Region? {
        lane.regions.filter { $0.contains(beat: beat) }.max { $0.serial < $1.serial }
    }

    private func takeSerial() -> Int {
        defer { nextSerial += 1 }
        return nextSerial
    }

    private func locate(_ id: Region.ID) -> (track: Int, lane: Int, region: Int)? {
        for (t, track) in tracks.enumerated() {
            for (l, lane) in track.lanes.enumerated() {
                if let r = lane.regions.firstIndex(where: { $0.id == id }) {
                    return (t, l, r)
                }
            }
        }
        return nil
    }
}
