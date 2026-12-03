import AppKit
import SwiftUI

/// Tidy TL と同じダークの配色。メインウインドウはダーク表示で固定する
enum Theme {
    static let chrome = Color(hex: 0x292929)
    static let panel = Color(hex: 0x262626)
    static let lane = Color(hex: 0x1E1E1E)
    static let separator = Color(hex: 0x151515)

    static let control = Color(hex: 0x3C3C3C)
    static let controlBorder = Color(hex: 0x4C4C4C)

    static let text = Color(hex: 0xE8E8EB)
    static let secondaryText = Color(hex: 0xB5B5BC)
    static let accent = Color(hex: 0x377FD1)
    static let accentText = Color(hex: 0x70AEF8)

    static let lcdBackground = Color(hex: 0x1B201D)
    static let lcdBorder = Color(hex: 0x53564E)
    static let lcdText = Color(hex: 0xEDF1E7)

    static let playhead = Color(hex: 0xE5534B)
    static let waveform = Color(hex: 0x6FB7C9)
    static let barLine = Color.white.opacity(0.12)
    static let beatLine = Color.white.opacity(0.04)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// "#RRGGBB" または "RRGGBB"
    init?(hexString: String) {
        guard let rgb = RGB(hex: hexString) else { return nil }
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// sRGB の "#RRGGBB"
    var hexString: String {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        func component(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", component(rgb.redComponent), component(rgb.greenComponent), component(rgb.blueComponent))
    }
}

/// sRGB の色(0...1)
struct RGB: Hashable {
    var r: Double
    var g: Double
    var b: Double

    static let white = RGB(r: 1, g: 1, b: 1)

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// "#RRGGBB" から作る
    init?(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        r = Double((value >> 16) & 0xFF) / 255
        g = Double((value >> 8) & 0xFF) / 255
        b = Double(value & 0xFF) / 255
    }

    /// OKLab(L, a, b)。グラデーションを OKLab で混ぜると、途中の色がくすまずに自然につながる
    var oklab: SIMD3<Float> {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let lr = linear(r), lg = linear(g), lb = linear(b)
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        return SIMD3(
            Float(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s),
            Float(1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s),
            Float(0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
        )
    }
}

/// コントロールバーのボタン(角丸 5、細い枠線)
struct ChromeButtonStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .frame(minWidth: 30, minHeight: 26)
            .background(isActive ? Theme.accent : Theme.control, in: .rect(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.controlBorder, lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// 角丸の囲みにラベルと入力欄を並べるグループ(Tidy TL と同じ)
struct FormBox<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: 10))
    }
}

/// FormBox の 1 行(左にラベル、右に入力欄)
struct FormRow<Field: View>: View {
    let label: String
    @ViewBuilder var field: Field

    var body: some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            field
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
