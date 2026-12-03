import SwiftUI

/// 上部のコントロールバー。左に出力・書き出し、中央に再生ボタンと LCD、右に表示の設定(Tidy TL と同じ並び)
struct ControlBar: View {
    @Bindable var transport: TransportState
    @Environment(\.openWindow) private var openWindow
    @Environment(AudioTrack.self) private var audio
    @Environment(ProjectStore.self) private var project

    var body: some View {
        ZStack {
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Button {
                        openWindow(id: WindowID.output)
                    } label: {
                        Label("Output", systemImage: "rectangle.on.rectangle")
                            .labelStyle(.titleAndIcon)
                    }
                    .help("Open the output window. Move it to a projector or second display and double-click for full screen.")
                    Button {
                        project.isExporting = true
                    } label: {
                        Label("Export Movie", systemImage: "square.and.arrow.up")
                            .labelStyle(.titleAndIcon)
                    }
                    .help("Render the timeline to a movie file (⇧⌘E)")
                }
                Spacer()
                timelineControls
            }

            HStack(spacing: 12) {
                transportButtons
                LCDDisplay(transport: transport)
            }
        }
        .buttonStyle(ChromeButtonStyle())
        .padding(.horizontal, 12)
        .frame(height: 56)
        .background(Theme.chrome)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }

    private var transportButtons: some View {
        HStack(spacing: 4) {
            Button(action: transport.returnToStart) {
                Image(systemName: "backward.end.fill")
            }
            // Return キーは TimelineInputMonitor で扱う(文字入力中は反応しないように)
            .help("Go to Beginning (Return)")
            Button(action: transport.stop) {
                Image(systemName: "stop.fill")
            }
            .help("Stop")
            Button(action: transport.togglePlay) {
                Image(systemName: transport.isPlaying ? "pause.fill" : "play.fill")
            }
            .keyboardShortcut(.space, modifiers: [])
            .help("Play / Pause (Space)")
            Button {
                transport.isCycleEnabled.toggle()
            } label: {
                Image(systemName: "repeat")
            }
            .buttonStyle(ChromeButtonStyle(isActive: transport.isCycleEnabled))
            .help("Cycle")
        }
        .font(.system(size: 12))
    }

    private var timelineControls: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Text("Speed")
                    .foregroundStyle(transport.playbackRate == .normal ? Theme.secondaryText : Theme.outputActive)
                Picker("Speed", selection: $transport.playbackRate) {
                    ForEach(PlaybackRate.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            .help("Playback Speed. The song is silent when not 1×.")
            HStack(spacing: 6) {
                Text("Snap")
                    .foregroundStyle(Theme.secondaryText)
                Picker("Snap", selection: $transport.snap) {
                    ForEach(SnapDivision.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            HStack(spacing: 4) {
                Text("Length")
                    .foregroundStyle(Theme.secondaryText)
                TextField("Length", value: Binding(
                    get: { MainActor.assumeIsolated { transport.barCount } },
                    set: { count in MainActor.assumeIsolated { transport.setBarCount(count) } }
                ), format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48)
                Text("bars")
                    .foregroundStyle(Theme.secondaryText)
                Button {
                    transport.fitLength(toSeconds: audio.endSeconds)
                } label: {
                    Image(systemName: "arrow.left.and.right.square")
                }
                .buttonStyle(.borderless)
                .disabled(audio.endSeconds <= 0)
                .help("Fit Length to Audio")
            }
            .help("Song length in bars")
            zoomSlider(systemImage: "arrow.left.and.right", value: $transport.horizontalZoomLevel, range: log(TransportState.pixelsPerBeatRange.lowerBound)...log(TransportState.pixelsPerBeatRange.upperBound), help: "Horizontal Zoom (Pinch or ⌘ + Horizontal Scroll)")
            zoomSlider(systemImage: "arrow.up.and.down", value: $transport.laneHeight, range: TransportState.laneHeightRange, help: "Vertical Zoom (⌘ + Vertical Scroll)")
        }
        .font(.system(size: 11))
    }

    private func zoomSlider(systemImage: String, value: Binding<Double>, range: ClosedRange<Double>, help: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondaryText)
            Slider(value: value, in: range)
                .controlSize(.mini)
                .frame(width: 54)
        }
        .help(help)
    }
}

/// Logic Pro 風の LCD 表示(位置・時間・テンポ・拍子)。説明の文字は出さず数字だけを大きく表示する
private struct LCDDisplay: View {
    @Bindable var transport: TransportState

    var body: some View {
        HStack(spacing: 14) {
            Text(transport.positionText)
                .font(.system(size: 28, design: .monospaced))
                .frame(width: 176, alignment: .leading)
                .help("Position (Bar.Beat.Division.Tick)")
            separator
            Text(transport.timeText)
                .font(.system(size: 28, design: .monospaced))
                .frame(width: 136, alignment: .leading)
                .help("Time")
            separator
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("BPM", value: $transport.currentTempo, format: .number.precision(.fractionLength(2)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, design: .monospaced))
                    .frame(width: 84)
                Text("BPM")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
            }
            .help("Tempo")
            separator
            Text("\(transport.beatsPerBar)/\(transport.beatUnit)")
                .font(.system(size: 22, design: .monospaced))
                .help("Time Signature")
        }
        .lineLimit(1)
        .foregroundStyle(Theme.lcdText)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.lcdBackground, in: .rect(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.lcdBorder, lineWidth: 0.5))
    }

    private var separator: some View {
        Theme.lcdSeparator.frame(width: 1, height: 32)
    }
}
