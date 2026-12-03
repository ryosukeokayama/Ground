import SwiftUI

/// 色を選ぶ共通部品(色ウェル・HEX 入力・プリセット)。
/// グラデーションの色ボタンと、歌詞の文字色で同じものを使う(Tidy TL と同じ部品)。
struct ColorSelectionFields: View {
    @Binding var hex: String
    var title: String = "Color"

    static let presets: [(String, String)] = [
        ("White", "#FFFFFF"), ("Red", "#FF0000"), ("Orange", "#FF8000"), ("Yellow", "#FFFF00"), ("Green", "#00FF00"),
        ("Cyan", "#00FFFF"), ("Blue", "#0000FF"), ("Purple", "#8000FF"), ("Magenta", "#FF00FF"),
    ]

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { Color(hexString: hex) ?? .white },
            set: { hex = $0.hexString }
        ), supportsOpacity: false)
        TextField("HEX", text: $hex)
            .font(.body.monospaced())
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 6), count: 9), spacing: 6) {
            ForEach(Self.presets, id: \.1) { preset in
                Button {
                    hex = preset.1
                } label: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hexString: preset.1) ?? .white)
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help(preset.0)
            }
        }
    }
}

/// 色見本のボタン。押すと色選択画面をポップオーバーで開く
struct ColorSwatchButton: View {
    @Binding var hex: String
    var title: String = "Color"
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(hexString: hex) ?? .white)
                .frame(width: 24, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.35), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .help(title)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Form {
                Section(title) {
                    ColorSelectionFields(hex: $hex, title: title)
                }
            }
            .formStyle(.grouped)
            .frame(width: 300)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
