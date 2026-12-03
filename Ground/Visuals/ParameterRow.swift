import SwiftUI

/// 設定項目 1 行。音に反応させているときは、値の代わりに Quiet〜Loud の間を動く(Tidy TL と同じ操作)
struct ParameterRow: View {
    let title: String
    @Binding var parameter: GroundParameter
    @State private var isShowingReaction = false

    var body: some View {
        let isReactive = parameter.reaction.source != .off
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            if isReactive {
                Text("\(parameter.reaction.source.title) · \(percent(parameter.reaction.minimum))–\(percent(parameter.reaction.maximum))")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.accentText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Slider(value: $parameter.value, in: 0...1)
                    .controlSize(.small)
                Text(percent(parameter.value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
            Button {
                isShowingReaction.toggle()
            } label: {
                Image(systemName: "waveform")
                    .foregroundStyle(isReactive ? Theme.accentText : .secondary)
            }
            .buttonStyle(.borderless)
            .help("Audio Reaction")
            .popover(isPresented: $isShowingReaction, arrowEdge: .trailing) {
                ParameterReactionEditor(title: title, parameter: $parameter)
            }
        }
        .font(.system(size: 11))
        .contentShape(.rect)
        .contextMenu {
            Menu("React To") {
                ForEach(AudioBand.allCases) { band in
                    Button(band.title) {
                        if band != .off && parameter.reaction.source == .off {
                            // はじめて反応させるときは、今の値から上へ動かす
                            parameter.reaction.minimum = min(parameter.value, 0.8)
                            parameter.reaction.maximum = 1
                        }
                        parameter.reaction.source = band
                    }
                }
            }
            Button("Audio Reaction Settings…") { isShowingReaction = true }
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

/// React to / Sensitivity / Value range
struct ParameterReactionEditor: View {
    let title: String
    @Binding var parameter: GroundParameter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(title) · Audio Reaction")
                .font(.headline)
            Picker("React To", selection: $parameter.reaction.source) {
                ForEach(AudioBand.allCases) { Text($0.title).tag($0) }
            }
            row("Sensitivity", value: $parameter.reaction.sensitivity)
            row("Quiet", value: $parameter.reaction.minimum)
            row("Loud", value: $parameter.reaction.maximum)
            Text("Quiet and Loud set the value range: the setting moves between them with the song. Bass follows kicks, High follows hi-hats. Beat and Bar pulse with the BPM, even without a song.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 290)
    }

    private func row(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 72, alignment: .leading)
            Slider(value: value, in: 0...1)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
        .disabled(parameter.reaction.source == .off)
    }
}

/// 見出し付きの囲み
struct InspectorSection<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let systemImage {
                Label(title, systemImage: systemImage).font(.system(size: 12, weight: .semibold))
            } else {
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: 8))
    }
}

/// 色の並びの見本
struct GradientBar: View {
    let colors: [ColorStop]
    var height: CGFloat = 14

    var body: some View {
        let stops = colors.sorted { $0.position < $1.position }
            .compactMap { stop in Color(hexString: stop.hex).map { Gradient.Stop(color: $0, location: stop.position) } }
        RoundedRectangle(cornerRadius: 4)
            .fill(LinearGradient(stops: stops.isEmpty ? [.init(color: .black, location: 0)] : stops, startPoint: .leading, endPoint: .trailing))
            .frame(height: height)
    }
}
