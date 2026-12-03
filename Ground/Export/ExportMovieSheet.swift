import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 動画の書き出しの設定と進み具合
struct ExportMovieSheet: View {
    @Bindable var exporter: MovieExporter
    var transport: TransportState
    @Environment(TimelineStore.self) private var timeline
    @Environment(AudioTrack.self) private var audio
    @Environment(\.dismiss) private var dismiss
    @State private var settings = MovieExporter.Settings()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export Movie")
                .font(.headline)
            Text("Renders every frame offline at full quality, including lyrics and effects, so nothing is dropped. Loops blend their end into their start for a seamless repeat.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            FormBox {
                FormRow(label: "Range") {
                    Picker("Range", selection: $settings.range) {
                        ForEach(MovieExporter.Settings.Range.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                }
                if settings.range == .loop {
                    FormRow(label: "Loop Length") {
                        Picker("Loop Length", selection: $settings.loopBars) {
                            ForEach([1, 2, 4, 8, 16, 32], id: \.self) { Text("\($0) bars").tag($0) }
                        }
                        .labelsHidden()
                    }
                    FormRow(label: "Seamless") {
                        Toggle("Blend the end into the start", isOn: $settings.seamlessLoop)
                    }
                }
                FormRow(label: "Frame Rate") {
                    Picker("Frame Rate", selection: $settings.framesPerSecond) {
                        Text("24").tag(24)
                        Text("30").tag(30)
                        Text("60").tag(60)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
                FormRow(label: "Size") {
                    Picker("Size", selection: $settings.resolution) {
                        ForEach(MovieExporter.Settings.Resolution.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                }
                FormRow(label: "Format") {
                    Picker("Format", selection: $settings.codec) {
                        ForEach(MovieExporter.Settings.Codec.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                }
                FormRow(label: "Quality") {
                    Picker("Quality", selection: $settings.quality) {
                        ForEach(MovieExporter.Settings.Quality.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                }
                FormRow(label: "Audio") {
                    Toggle("Include the song", isOn: $settings.includesAudio)
                        .disabled(audio.url == nil || settings.range == .loop)
                }
                FormRow(label: "Length") {
                    Text(lengthText).monospacedDigit()
                }
            }
            if exporter.isExporting || !exporter.status.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: exporter.progress)
                    Text(exporter.status)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            if let error = exporter.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                if exporter.isExporting {
                    Button("Cancel", action: exporter.cancel)
                } else {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Export…", action: chooseFileAndExport)
                        .keyboardShortcut(.defaultAction)
                        .disabled(settings.range == .selection && timeline.selectedRegionIDs.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { if audio.url == nil { settings.includesAudio = false } }
    }

    private var lengthText: String {
        let range = MovieExporter.secondsRange(for: settings, timeline: timeline, transport: transport, audio: audio)
        let length = range.upperBound - range.lowerBound
        let seconds = Int(length.rounded(.up))
        let frames = Int((length * Double(settings.framesPerSecond)).rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60) + " · \(frames) frames"
    }

    private func chooseFileAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [settings.codec == .proRes422HQ ? .quickTimeMovie : .mpeg4Movie]
        panel.nameFieldStringValue = "Ground.\(settings.codec.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let settings = settings
        Task {
            await exporter.export(settings: settings, to: url, timeline: timeline, transport: transport, audio: audio)
        }
    }
}
