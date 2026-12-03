import SwiftUI

/// メインウインドウ。左にプリセット、中央にプレビューとタイムライン、右に編集パネル
struct MainWindow: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(AudioTrack.self) private var audio
    @Environment(Transport.self) private var transport
    @Environment(ProjectStore.self) private var project
    @Environment(\.openWindow) private var openWindow
    @AppStorage("previewSamples") private var previewSamples = 1
    @State private var isShowingExport = false
    @State private var exporter = MovieExporter()

    var body: some View {
        HStack(spacing: 0) {
            PresetBrowser()
                .frame(width: 240)
            Divider()
            VStack(spacing: 0) {
                preview
                Divider()
                TimelinePanel()
                    .frame(height: 170)
            }
            Divider()
            InspectorPanel()
                .frame(width: 340)
        }
        .background(Theme.chrome)
        .navigationTitle(project.title)
        .toolbar { toolbar }
        .sheet(isPresented: $isShowingExport) {
            ExportMovieSheet(exporter: exporter)
        }
        .alert("Ground", isPresented: Binding(
            get: { project.errorMessage != nil || audio.errorMessage != nil },
            set: { if !$0 { project.errorMessage = nil; audio.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(project.errorMessage ?? audio.errorMessage ?? "")
        }
        .onChange(of: audio.importCount) {
            // 新しく曲を読み込んだら頭から
            transport.seek(to: 0)
        }
    }

    private var preview: some View {
        ZStack {
            Color.black
            GroundPreview(scenes: scenes, audio: audio, transport: transport, samples: previewSamples)
                .aspectRatio(16 / 9, contentMode: .fit)
            if scenes.clips.isEmpty {
                VStack(spacing: 6) {
                    Text("Pick a preset to start")
                        .font(.title3.weight(.semibold))
                    Text("Import a song, set the BPM, then add scenes along the timeline.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("Import Song", systemImage: "music.note") { audio.chooseFile() }
                .help("Import Song")
        }
        ToolbarItem(placement: .principal) {
            TransportBar()
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Preview Quality", selection: $previewSamples) {
                Text("Draft").tag(1)
                Text("High").tag(2)
            }
            .pickerStyle(.segmented)
            .help("Preview quality (export always uses the quality chosen in Export)")
            Button("Output Window", systemImage: "rectangle.on.rectangle") { openWindow(id: WindowID.output) }
                .help("Open the output window to show full screen on a second display")
            Button("Export Movie…", systemImage: "square.and.arrow.up") { isShowingExport = true }
                .help("Export Movie")
        }
    }
}

/// 再生ボタン・位置・BPM
struct TransportBar: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(Transport.self) private var transport
    @State private var tapTimes: [Date] = []

    var body: some View {
        @Bindable var scenes = scenes
        @Bindable var transport = transport
        HStack(spacing: 8) {
            Button("Go to Start", systemImage: "backward.end.fill") { transport.seek(to: 0) }
                .labelStyle(.iconOnly)
            Button(transport.isPlaying ? "Pause" : "Play", systemImage: transport.isPlaying ? "pause.fill" : "play.fill") { transport.toggle() }
                .labelStyle(.iconOnly)
            Toggle("Loop", systemImage: "repeat", isOn: $transport.isLooping)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
            TimeDisplay()
            HStack(spacing: 4) {
                TextField("BPM", value: $scenes.bpm, format: .number.precision(.fractionLength(0...2)))
                    .frame(width: 56)
                    .multilineTextAlignment(.trailing)
                Text("BPM").font(.system(size: 10)).foregroundStyle(.secondary)
                Button("Tap") { tap() }
                    .help("Tap along with the beat to set the BPM")
            }
            HStack(spacing: 4) {
                Text("Downbeat").font(.system(size: 10)).foregroundStyle(.secondary)
                TextField("Downbeat", value: $scenes.downbeatSeconds, format: .number.precision(.fractionLength(0...3)))
                    .frame(width: 56)
                    .multilineTextAlignment(.trailing)
                    .help("Seconds into the song where bar 1 starts")
                Text("s").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .controlSize(.small)
    }

    /// 最後の 4 回の間隔の平均から BPM を求める(2 秒空いたらやり直し)
    private func tap() {
        let now = Date()
        if let last = tapTimes.last, now.timeIntervalSince(last) > 2 { tapTimes = [] }
        tapTimes.append(now)
        tapTimes = Array(tapTimes.suffix(5))
        guard tapTimes.count >= 2, let first = tapTimes.first else { return }
        let interval = now.timeIntervalSince(first) / Double(tapTimes.count - 1)
        scenes.bpm = (60 / interval * 10).rounded() / 10
    }
}

/// 小節.拍 と 分:秒(ここだけが毎コマ描き直される)
struct TimeDisplay: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(Transport.self) private var transport

    var body: some View {
        let seconds = transport.seconds
        let beat = scenes.beat(atSeconds: seconds)
        let beatsPerBar = Double(max(scenes.beatsPerBar, 1))
        let bar = Int((beat / beatsPerBar).rounded(.down)) + 1
        let beatInBar = Int((beat - (beat / beatsPerBar).rounded(.down) * beatsPerBar).rounded(.down)) + 1
        HStack(spacing: 10) {
            Text(String(format: "%3d.%d", bar, beatInBar))
            Text(String(format: "%d:%05.2f", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60)))
                .foregroundStyle(Theme.lcdText.opacity(0.7))
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(Theme.lcdText)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Theme.lcdBackground, in: .rect(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lcdBorder, lineWidth: 0.5))
    }
}
