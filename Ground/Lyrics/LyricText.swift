import AppKit
import Foundation

/// 歌詞トラックのリージョン 1 つ分の文字
struct LyricText: Hashable, Codable {
    var text = ""
    /// フォントの PostScript 名(Mac に入っているフォント)
    var fontName = "HelveticaNeue-Bold"
    /// 文字の大きさ(画面の高さに対する割合。Fill Height のときは使わない)
    var size = 0.1
    var alignment: LyricAlignment = .center
    /// 縦の位置(0 = 上、0.5 = 真ん中、1 = 下)
    var verticalPosition = 0.5
    /// 左右の余白(画面の幅に対する割合)
    var margin = 0.06
    var colorHex = "#FFFFFF"
    var opacity = 1.0
    var style: LyricStyle = .solid
    /// 字間(文字の大きさに対する割合。マイナスで詰める)
    var tracking = 0.0
    /// 行間(1 = 文字の大きさと同じ)
    var lineSpacing = 1.1
    /// 影の濃さ
    var shadow = 0.35
    /// 縁取りの太さ(Outline のとき)
    var strokeWidth = 0.04
    /// 画面の上から下まで文字を引き伸ばす(ダイナミックな見せ方)
    var fillsHeight = false
    var isUppercase = false
    /// ガラスの屈折の強さ(Glass のとき)
    var refraction = 0.5
    /// ガラスのすりガラス具合(Glass のとき)
    var frost = 0.5

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = LyricText()
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? defaults.text
        fontName = try container.decodeIfPresent(String.self, forKey: .fontName) ?? defaults.fontName
        size = try container.decodeIfPresent(Double.self, forKey: .size) ?? defaults.size
        alignment = try container.decodeIfPresent(LyricAlignment.self, forKey: .alignment) ?? defaults.alignment
        verticalPosition = try container.decodeIfPresent(Double.self, forKey: .verticalPosition) ?? defaults.verticalPosition
        margin = try container.decodeIfPresent(Double.self, forKey: .margin) ?? defaults.margin
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? defaults.colorHex
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? defaults.opacity
        style = try container.decodeIfPresent(LyricStyle.self, forKey: .style) ?? defaults.style
        tracking = try container.decodeIfPresent(Double.self, forKey: .tracking) ?? defaults.tracking
        lineSpacing = try container.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? defaults.lineSpacing
        shadow = try container.decodeIfPresent(Double.self, forKey: .shadow) ?? defaults.shadow
        strokeWidth = try container.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? defaults.strokeWidth
        fillsHeight = try container.decodeIfPresent(Bool.self, forKey: .fillsHeight) ?? defaults.fillsHeight
        isUppercase = try container.decodeIfPresent(Bool.self, forKey: .isUppercase) ?? defaults.isUppercase
        refraction = try container.decodeIfPresent(Double.self, forKey: .refraction) ?? defaults.refraction
        frost = try container.decodeIfPresent(Double.self, forKey: .frost) ?? defaults.frost
    }

    /// 実際に描く文字(大文字にする設定を反映)
    var displayText: String { isUppercase ? text.uppercased() : text }
}

enum LyricAlignment: String, Codable, CaseIterable, Identifiable {
    case left, center, right
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        }
    }
}

/// 文字の質感
enum LyricStyle: String, Codable, CaseIterable, Identifiable {
    /// 塗りつぶし
    case solid
    /// 半透明のガラス(後ろの映像が屈折して透ける)
    case glass
    /// 縁取りだけ
    case outline

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// フォントを選ぶための一覧(Mac に入っているフォント)
enum LyricFonts {
    struct Member: Hashable, Identifiable {
        var postScriptName: String
        var styleName: String
        var id: String { postScriptName }
    }

    /// 画面いっぱいに引き伸ばして映える、縦長で太いフォント(Mac に最初から入っているもの)
    static let dynamicPresets: [(title: String, postScriptName: String)] = [
        ("Impact", "Impact"),
        ("Futura Condensed ExtraBold", "Futura-CondensedExtraBold"),
        ("Helvetica Neue Condensed Black", "HelveticaNeue-CondensedBlack"),
        ("DIN Condensed Bold", "DINCondensed-Bold"),
        ("Avenir Next Condensed Heavy", "AvenirNextCondensed-Heavy"),
        ("Gill Sans UltraBold", "GillSans-UltraBold"),
        ("Hiragino Sans W9", "HiraginoSans-W9"),
    ]

    static var families: [String] {
        NSFontManager.shared.availableFontFamilies
    }

    static func members(of family: String) -> [Member] {
        (NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []).compactMap { entry in
            guard entry.count >= 2, let name = entry[0] as? String, let style = entry[1] as? String else { return nil }
            return Member(postScriptName: name, styleName: style)
        }
    }

    static func family(of postScriptName: String) -> String? {
        NSFont(name: postScriptName, size: 12)?.familyName
    }

    /// 見つからないフォントはシステムの太字にする
    static func font(named postScriptName: String, size: CGFloat) -> CTFont {
        if NSFont(name: postScriptName, size: size) != nil {
            return CTFontCreateWithName(postScriptName as CFString, size, nil)
        }
        return NSFont.systemFont(ofSize: size, weight: .bold) as CTFont
    }
}
