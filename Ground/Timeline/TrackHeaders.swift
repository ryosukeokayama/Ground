import SwiftUI

enum TrackMetrics {
    /// 縦ズームでレーンと同じ割合で拡大する(標準のレーン 84 に対してグループ行 44)
    static func groupRowHeight(laneHeight: Double) -> CGFloat {
        max(22, laneHeight * 44 / 84)
    }

    /// これより低いと詳細の文字が読みにくくなるので、名前と値だけを中央に表示する
    static let compactGroupRowHeight: CGFloat = 40
    static let compactLaneHeight: CGFloat = 56
    /// 入れ子のトラックを右へずらす幅(Tidy TL と同じ。Ground では使っていない)
    static let nestedIndent: CGFloat = 14
}

/// 左側のトラック見出し。右側のレーンと同じ高さで並べる
struct TrackHeaderColumn: View {
    var transport: TransportState
    @Environment(TimelineStore.self) private var timeline

    var body: some View {
        let groupHeight = TrackMetrics.groupRowHeight(laneHeight: transport.laneHeight)
        VStack(spacing: 0) {
            ForEach(timeline.rows) { row in
                switch row {
                case .track(let track, let isNested):
                    GroupHeader(track: track, isNested: isNested, isCompact: groupHeight < TrackMetrics.compactGroupRowHeight)
                        .frame(height: groupHeight)
                    if track.isExpanded {
                        ForEach(track.lanes) { lane in
                            LaneHeader(
                                lane: lane, beat: transport.positionInBeats,
                                isCompact: transport.laneHeight < TrackMetrics.compactLaneHeight
                            )
                                .padding(.leading, isNested ? TrackMetrics.nestedIndent : 0)
                                .background(Theme.trackControls)
                                .frame(height: transport.laneHeight)
                        }
                    }
                }
            }
        }
    }
}

private struct GroupHeader: View {
    let track: Track
    var isNested = false
    let isCompact: Bool
    @Environment(TimelineStore.self) private var timeline
    @State private var isRenaming = false
    @State private var draftName = ""
    @State private var isDropTarget = false
    @FocusState private var isNameFocused: Bool

    private var summary: String {
        let count = track.lanes.reduce(0) { $0 + $1.regions.count }
        let regions = "\(count) region\(count == 1 ? "" : "s")"
        switch track.kind {
        case .visual: return "Visual · \(regions) · upper tracks play in front"
        case .effect: return "Effects · \(regions) · applied to the whole picture"
        case .text: return "Lyrics · \(regions)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Button {
                    timeline.toggleExpanded(track.id)
                } label: {
                    Image(systemName: track.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 12)
                }
                .buttonStyle(.plain)
                if isRenaming {
                    TextField("Track Name", text: $draftName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .focused($isNameFocused)
                        .onSubmit(commitRename)
                        .onExitCommand { isRenaming = false }
                        .onChange(of: isNameFocused) { _, focused in
                            if !focused { commitRename() }
                        }
                } else {
                    Image(systemName: track.kind.systemImage)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.accentText)
                    Text(track.name)
                        .font(.system(size: 13, weight: .semibold))
                        .onTapGesture(count: 2, perform: startRename)
                        .help("Double-click to rename · Drag the header to reorder")
                }
            }
            if !isCompact {
                Text(summary)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.leading, 19)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.leading, isNested ? TrackMetrics.nestedIndent : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.fixtureHeader.opacity(isNested ? 0.6 : 1))
        // ドラッグ中のトラックをここへ落とすと、このトラックの上に入る(トラス列の中なら列の上に入る)
        .overlay(alignment: .top) {
            if isDropTarget { Theme.accentText.frame(height: 2) }
        }
        .clipped()
        .draggable(track.id.uuidString) {
            Label(track.name, systemImage: "line.3.horizontal")
                .padding(6)
                .background(Theme.fixtureHeader, in: .rect(cornerRadius: 4))
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            timeline.moveTrack(id, before: track.id)
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
        .contextMenu {
            Button("Rename…", action: startRename)
            if track.kind == .text {
                Button("Add Lyrics…") { timeline.lyricsSheetTrackID = track.id }
            }
            Button("Add Effect Track Above") { timeline.addTrack(kind: .effect, above: track.id) }
            if !isNested {
                Button("Move Up") { timeline.moveTrack(track.id, by: -1) }
                    .disabled(!timeline.canMoveTrack(track.id, by: -1))
                Button("Move Down") { timeline.moveTrack(track.id, by: 1) }
                    .disabled(!timeline.canMoveTrack(track.id, by: 1))
            }
            Divider()
            Button("Delete Track", role: .destructive) { timeline.removeTrack(track.id) }
        }
    }
}

extension GroupHeader {
    private func startRename() {
        draftName = track.name
        isRenaming = true
        // 入力欄ができてからカーソルを入れる
        DispatchQueue.main.async { isNameFocused = true }
    }

    private func commitRename() {
        guard isRenaming else { return }
        timeline.renameTrack(track.id, to: draftName)
        isRenaming = false
    }
}

private struct LaneHeader: View {
    let lane: Lane
    let beat: Double
    let isCompact: Bool
    @Environment(TimelineStore.self) private var timeline

    private var subtitle: String {
        switch lane.kind {
        case .visual: "Double-click a region to set the background and colors"
        case .effect: "Flash, segments, hue invert, glass, distort, noise"
        case .text: "Double-click a region to edit the words"
        }
    }

    var body: some View {
        let active = TimelineStore.activeRegion(in: lane, at: beat)

        HStack(alignment: isCompact ? .center : .top, spacing: 0) {
            Theme.accentText
                .frame(width: 3)
                .padding(.vertical, isCompact ? 4 : 8)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(lane.kind.title)
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(active?.value.label ?? "—")
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: 150, alignment: .trailing)
                }
                if lane.kind == .visual, !lane.automation.isEmpty || timeline.showsAutomation {
                    Label("Brightness \(Int((lane.brightness(at: beat) * 100).rounded()))%", systemImage: "sun.max")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.brightnessAutomation)
                }
                if !isCompact {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.top, isCompact ? 0 : 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCompact ? .leading : .topLeading)
        .background(Theme.trackControls)
        .clipped()
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }
}
