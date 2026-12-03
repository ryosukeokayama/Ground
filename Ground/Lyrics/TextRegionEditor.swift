import SwiftUI

/// 歌詞トラックのリージョンの編集画面。文字・フォント・大きさ・揃え・色・質感を決める
struct TextRegionEditor: View {
    let regionID: Region.ID
    @Environment(TimelineStore.self) private var timeline

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextStyleFields(text: text, showsWords: true)
                RegionTimingSection(regionID: regionID)
            }
            .padding(12)
        }
        .frame(width: 380, height: 600)
    }

    private var text: Binding<LyricText> {
        Binding(
            get: { MainActor.assumeIsolated { timeline.region(regionID)?.lyricText ?? LyricText() } },
            set: { newValue in MainActor.assumeIsolated { timeline.updateRegion(regionID) { $0.lyricText = newValue } } }
        )
    }
}

/// 文字の設定欄。リージョンの編集画面と、歌詞をまとめて入れるシートで同じものを使う
struct TextStyleFields: View {
    @Binding var text: LyricText
    /// 文字そのものの入力欄を出すか
    var showsWords = false

    var body: some View {
        if showsWords {
            InspectorSection(title: "Words") {
                TextEditor(text: $text.text)
                    .font(.system(size: 13))
                    .frame(height: 64)
                    .scrollContentBackground(.hidden)
                    .background(Color.black.opacity(0.2), in: .rect(cornerRadius: 4))
                Toggle("All Caps", isOn: $text.isUppercase)
            }
        }
        InspectorSection(title: "Font") {
            FontPicker(postScriptName: $text.fontName)
            Toggle("Fill Height (stretch from top to bottom)", isOn: $text.fillsHeight)
                .help("Stretches each line to fill the screen from top to bottom. Tall, condensed fonts like Impact look best.")
            if text.fillsHeight {
                Menu("Dynamic Fonts") {
                    ForEach(LyricFonts.dynamicPresets, id: \.postScriptName) { preset in
                        Button(preset.title) { text.fontName = preset.postScriptName }
                    }
                }
                .fixedSize()
            } else {
                slider("Size", value: $text.size, range: 0.02...0.5, format: { "\(Int(($0 * 100).rounded()))%" })
                slider("Line Spacing", value: $text.lineSpacing, range: 0.6...2, format: { String(format: "%.2f", $0) })
            }
            slider("Tracking", value: $text.tracking, range: -0.1...0.5, format: { String(format: "%+.2f", $0) })
        }
        InspectorSection(title: "Layout") {
            Picker("Align", selection: $text.alignment) {
                ForEach(LyricAlignment.allCases) { alignment in
                    Label(alignment.title, systemImage: alignment.systemImage).tag(alignment)
                }
            }
            .pickerStyle(.segmented)
            if !text.fillsHeight {
                slider("Vertical", value: $text.verticalPosition, range: 0...1, format: { value in
                    value < 0.34 ? "Top" : value > 0.66 ? "Bottom" : "Middle"
                })
            }
            slider("Margin", value: $text.margin, range: 0...0.3, format: { "\(Int(($0 * 100).rounded()))%" })
        }
        InspectorSection(title: "Look") {
            Picker("Style", selection: $text.style) {
                ForEach(LyricStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 8) {
                ColorSwatchButton(hex: $text.colorHex, title: text.style == .glass ? "Tint" : "Color")
                Text(text.style == .glass ? "Tint" : "Color")
                Spacer()
            }
            slider("Opacity", value: $text.opacity, range: 0...1, format: { "\(Int(($0 * 100).rounded()))%" })
            switch text.style {
            case .solid:
                slider("Shadow", value: $text.shadow, range: 0...1, format: { "\(Int(($0 * 100).rounded()))%" })
            case .outline:
                slider("Line Width", value: $text.strokeWidth, range: 0.01...0.12, format: { String(format: "%.1f%%", $0 * 100) })
                slider("Shadow", value: $text.shadow, range: 0...1, format: { "\(Int(($0 * 100).rounded()))%" })
            case .glass:
                slider("Refraction", value: $text.refraction, range: 0...1, format: { "\(Int(($0 * 100).rounded()))%" })
                slider("Frost", value: $text.frost, range: 0...1, format: { "\(Int(($0 * 100).rounded()))%" })
                Text("Glass letters bend and blur the picture behind them. Lower the opacity for a subtler look.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: @escaping (Double) -> String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 84, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(format(value.wrappedValue))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
        .font(.system(size: 11))
    }
}

/// Mac に入っているフォントを、ファミリーと太さで選ぶ
struct FontPicker: View {
    @Binding var postScriptName: String
    @State private var families: [String] = []

    var body: some View {
        let family = LyricFonts.family(of: postScriptName) ?? ""
        VStack(alignment: .leading, spacing: 6) {
            Picker("Family", selection: Binding(
                get: { family },
                set: { newFamily in
                    // ファミリーを変えたら、同じ太さの名前があればそれ、なければ最初の太さにする
                    let members = LyricFonts.members(of: newFamily)
                    let currentStyle = LyricFonts.members(of: family).first { $0.postScriptName == postScriptName }?.styleName
                    postScriptName = (members.first { $0.styleName == currentStyle } ?? members.first)?.postScriptName ?? postScriptName
                }
            )) {
                if !families.contains(family) { Text(family.isEmpty ? postScriptName : family).tag(family) }
                ForEach(families, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Picker("Style", selection: $postScriptName) {
                ForEach(LyricFonts.members(of: family)) { member in
                    Text(member.styleName).tag(member.postScriptName)
                }
                if LyricFonts.members(of: family).isEmpty { Text(postScriptName).tag(postScriptName) }
            }
            Text("Aa あア 永")
                .font(.custom(postScriptName, size: 22))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { if families.isEmpty { families = LyricFonts.families } }
    }
}

/// 歌詞を貼り付けて、1 行ずつリージョンにして並べるシート
struct AddLyricsSheet: View {
    let trackID: Track.ID
    var transport: TransportState
    @Environment(TimelineStore.self) private var timeline
    @Environment(\.dismiss) private var dismiss
    @State private var lyrics = ""
    @State private var beatsPerLine = 8.0
    @State private var style = LyricText()
    @State private var startsAtPlayhead = true

    private var lines: [String] {
        lyrics.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Lyrics")
                .font(.headline)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $lyrics)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .background(Color.black.opacity(0.2), in: .rect(cornerRadius: 6))
                    Text("One region per line. Empty lines are skipped. (\(lines.count) line\(lines.count == 1 ? "" : "s"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text("Length per Line")
                        TextField("Beats", value: $beatsPerLine, format: .number.precision(.fractionLength(0...2)))
                            .frame(width: 56)
                        Text("beats")
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Start at Playhead (otherwise at bar 1)", isOn: $startsAtPlayhead)
                }
                .frame(width: 300)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        TextStyleFields(text: $style)
                    }
                }
                .frame(width: 360)
            }
            HStack {
                Text("You can fine-tune each line later: drag the regions to the vocals and double-click one to edit it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    let start = startsAtPlayhead ? transport.snapped(transport.positionInBeats) : 0
                    timeline.addLyricLines(lines, trackID: trackID, startBeat: start, lengthBeats: max(0.25, beatsPerLine), style: style)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(lines.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 720, height: 560)
    }
}
