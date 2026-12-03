import SwiftUI

/// メインのウインドウ(Tidy TL のタイムラインウインドウと同じ並び)。
/// 上にプレビュー、下にタイムラインを置き、間の境界をドラッグして大きさを変える。
/// プレビューは 0 まで縮められるので、タイムラインをいちばん上まで伸ばせる
struct TimelineWindow: View {
    let transport: TransportState
    @State private var exporter = MovieExporter()
    @Environment(TimelineStore.self) private var timeline
    @Environment(ProjectStore.self) private var project
    @Environment(AudioTrack.self) private var audio

    private var windowTitle: String { "\(project.displayName) - Ground" }

    var body: some View {
        @Bindable var project = project
        VStack(spacing: 0) {
            ControlBar(transport: transport)
            EditorToolbar()
            VSplitView {
                PreviewPane(transport: transport)
                    .frame(minHeight: 0, idealHeight: 340, maxHeight: .infinity)
                TimelineEditor(transport: transport)
                    .frame(minHeight: 160, idealHeight: 460, maxHeight: .infinity)
                    .layoutPriority(1)
            }
        }
        .background(Theme.lane)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .navigationTitle(windowTitle)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text(windowTitle)
                        .font(.system(size: 13, weight: .semibold))
                    if project.hasUnsavedChanges {
                        Text("Edited")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            // ボタンのようなガラスの背景を付けず、文字だけを表示する
            .sharedBackgroundVisibility(.hidden)
        }
        .frame(minWidth: 1100, minHeight: 600)
        .alert(
            "Ground",
            isPresented: Binding(
                get: { MainActor.assumeIsolated { project.errorMessage != nil || audio.errorMessage != nil } },
                set: { isPresented in
                    MainActor.assumeIsolated {
                        if !isPresented {
                            project.errorMessage = nil
                            audio.errorMessage = nil
                        }
                    }
                }
            )
        ) {
            Button("OK") {}
        } message: {
            Text(project.errorMessage ?? audio.errorMessage ?? "")
        }
        .sheet(isPresented: $project.isExporting) {
            ExportMovieSheet(exporter: exporter, transport: transport)
                .environment(timeline)
                .environment(audio)
        }
        .sheet(isPresented: Binding(
            get: { MainActor.assumeIsolated { timeline.lyricsSheetTrackID != nil } },
            set: { isPresented in MainActor.assumeIsolated { if !isPresented { timeline.lyricsSheetTrackID = nil } } }
        )) {
            if let trackID = timeline.lyricsSheetTrackID {
                AddLyricsSheet(trackID: trackID, transport: transport)
                    .environment(timeline)
            }
        }
        .background(WindowCloseGuard(project: project))
        .task { await audio.run(transport: transport) }
        // 曲を読み込んだら、タイムラインの長さを曲の終わりに合わせる
        .onChange(of: audio.importCount) {
            transport.fitLength(toSeconds: audio.endSeconds)
        }
        .task { await project.trackChanges() }
    }
}

/// 再生ヘッドの位置の映像。16:9 の枠で表示する
private struct PreviewPane: View {
    let transport: TransportState
    @Environment(TimelineStore.self) private var timeline
    @Environment(AudioTrack.self) private var audio

    var body: some View {
        ZStack {
            Color.black
            GroundPreview(timeline: timeline, transport: transport, audio: audio)
                .aspectRatio(16 / 9, contentMode: .fit)
        }
        .clipped()
    }
}

#Preview {
    let timeline = TimelineStore()
    let transport = TransportState()
    let audio = AudioTrack()
    TimelineWindow(transport: transport)
        .environment(timeline)
        .environment(ProjectStore(timeline: timeline, transport: transport, audio: audio))
        .environment(audio)
}
