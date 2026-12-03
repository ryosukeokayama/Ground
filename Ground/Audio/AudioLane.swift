import SwiftUI

/// テンポトラックの下の曲の波形。テンポの変化に合わせて伸び縮みして表示する。
/// 横にドラッグすると曲の頭の位置(オフセット)をずらせる。音声ファイルをドロップしても読み込める
struct AudioLane: View {
    var transport: TransportState
    var audio: AudioTrack
    let totalBeats: Int
    var xOffset: CGFloat

    @State private var dragBaseOffset: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = Int(geometry.size.width.rounded(.up))
            // 画面の 1pt ごとの、曲の中の秒数(テンポの変化を含めて計算する)
            let times: [Double] = audio.peaks.isEmpty ? [] : (0...width).map { x in
                transport.seconds(atBeat: (CGFloat(x) + xOffset) / transport.pixelsPerBeat) - audio.offsetSeconds
            }
            let peaks = audio.peaks
            let rate = audio.peaksPerSecond

            ZStack {
                Canvas { context, size in
                    guard times.count > 1 else { return }
                    let mid = size.height / 2
                    let amplitude = size.height / 2 - 4
                    var path = Path()
                    for x in 0..<(times.count - 1) {
                        let from = Int(times[x] * rate), to = max(from + 1, Int(times[x + 1] * rate))
                        guard to > 0, from < peaks.count else { continue }
                        var peak: Float = 0
                        for i in max(0, from)..<min(peaks.count, to) { peak = max(peak, peaks[i]) }
                        let h = max(0.5, CGFloat(peak) * amplitude)
                        path.addRect(CGRect(x: CGFloat(x), y: mid - h, width: 1, height: h * 2))
                    }
                    context.fill(path, with: .color(Theme.audioWaveform))
                }
                placeholder
            }
            .contentShape(.rect)
            .gesture(offsetDrag)
        }
        .background(Theme.audioLane)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            audio.importFile(at: url)
            return true
        }
        .help(audio.url == nil ? "Drop an audio file here, or click Import" : "Drag to line up the song with the bars")
    }

    @ViewBuilder
    private var placeholder: some View {
        if audio.isLoading {
            ProgressView().controlSize(.small)
        } else if audio.url == nil {
            Text(audio.missingPath != nil ? "Audio file not found. Click Import to locate it." : "Drop an audio file here")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// 曲全体を横にずらす。ずらす量はドラッグしている場所のテンポで秒に直す
    private var offsetDrag: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard audio.url != nil else { return }
                if dragBaseOffset == nil { dragBaseOffset = audio.offsetSeconds }
                let beat = (value.startLocation.x + xOffset) / transport.pixelsPerBeat
                let secondsPerPoint = 60 / transport.tempo(at: beat) / transport.pixelsPerBeat
                let offset = (dragBaseOffset ?? 0) + value.translation.width * secondsPerPoint
                audio.offsetSeconds = (offset * 1000).rounded() / 1000
            }
            .onEnded { _ in dragBaseOffset = nil }
    }
}

/// 左側の Audio レーンの見出し
struct AudioHeader: View {
    var audio: AudioTrack

    var body: some View {
        @Bindable var audio = audio
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label("Audio", systemImage: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    audio.isMuted.toggle()
                } label: {
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(audio.isMuted ? Theme.playhead : Theme.secondaryText)
                .help(audio.isMuted ? "Unmute" : "Mute")
                .disabled(audio.url == nil)
                Button {
                    audio.chooseFile()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
                .help("Import Audio…")
            }
            HStack(spacing: 6) {
                Text(audio.fileName ?? "No audio")
                    .font(.system(size: 10))
                    .foregroundStyle(audio.missingPath != nil ? Theme.playhead : Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if audio.url != nil {
                    Text(String(format: "%+.3fs", audio.offsetSeconds))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                        .help("Song start offset (drag the waveform to change)")
                }
            }
            if audio.url != nil {
                Slider(value: $audio.volume, in: 0...1)
                    .controlSize(.mini)
                    .help("Volume")
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.tempoHeader)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
        .contextMenu {
            Button("Import Audio…") { audio.chooseFile() }
            Button("Reset Offset") { audio.offsetSeconds = 0 }
                .disabled(audio.url == nil)
            Button("Remove Audio", role: .destructive) { audio.remove() }
                .disabled(audio.url == nil && audio.missingPath == nil)
        }
    }
}
