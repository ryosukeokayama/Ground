import SwiftUI

/// コントロールバーの下の編集ツールバー
struct EditorToolbar: View {
    @Environment(TimelineStore.self) private var timeline

    var body: some View {
        @Bindable var timeline = timeline
        HStack(spacing: 16) {
            Menu("View") {
                Toggle("Edit Automation", isOn: $timeline.showsAutomation)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Menu("Track") {
                Button("Add Visual Track", systemImage: "sparkles.tv") { timeline.addTrack(kind: .visual) }
                Button("Add Effect Track", systemImage: "bolt.fill") { timeline.addTrack(kind: .effect) }
                Button("Add Lyrics Track", systemImage: "textformat") { timeline.addTrack(kind: .text) }
                Divider()
                Button("Add Lyrics…", systemImage: "text.badge.plus") { addLyrics() }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button {
                addLyrics()
            } label: {
                Label("Add Lyrics", systemImage: "text.badge.plus")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondaryText)
            .help("Paste lyrics and place one region per line from the playhead")
            Theme.separator.frame(width: 1, height: 16)
            Button {
                timeline.showsAutomation.toggle()
            } label: {
                Label("Automation", systemImage: "chart.xyaxis.line")
            }
            .buttonStyle(.plain)
            .foregroundStyle(timeline.showsAutomation ? Theme.accentText : Theme.secondaryText)
            .help("Edit the Brightness automation on Visual lanes (Tempo can always be edited)")
            Picker("Curve", selection: $timeline.defaultCurve) {
                ForEach(AutomationCurve.allCases) { curve in
                    Label(curve.title, systemImage: curve.systemImage).tag(curve)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Curve for new automation points")
            Text(timeline.showsAutomation
                 ? "Double-click a Visual lane to add a Brightness point · Double-click a point to delete it"
                 : "⌘-click or ⌘-drag a lane to add a region · Double-click a region to edit it · Double-click the Tempo lane to add a point")
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer()
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Theme.editorToolbar)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }

    /// 選んでいる歌詞トラック(なければ最初の歌詞トラック、それもなければ新しく作る)へ歌詞を入れる
    private func addLyrics() {
        let selectedTrack = timeline.selectedRegions.first.flatMap { entry in
            timeline.tracks.first { track in track.kind == .text && track.lanes.contains { $0.id == entry.laneID } }
        }
        let track = selectedTrack ?? timeline.tracks.first { $0.kind == .text }
        timeline.lyricsSheetTrackID = track?.id ?? timeline.addTrack(kind: .text)
    }
}
