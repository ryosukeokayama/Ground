import Foundation

/// エフェクトトラックのリージョン 1 つ分のエフェクト。映像と歌詞を重ねた画面全体にかける
struct ScreenEffect: Hashable, Codable {
    var kind: ScreenEffectKind = .flash
    /// 強さ(音に反応させられる)。リージョンのフェードもこれに掛かる
    var amount = GroundParameter(value: 1)

    // MARK: 点滅(Flash・Segment Flash)
    /// 点滅の速さ
    var rate: FlashRate = .quarter
    /// リージョンの終わりまでにこの速さへ上げていく(ビルドアップ用)。nil なら一定
    var endRate: FlashRate?
    /// 白く光らせるか、黒く消すか
    var flashMode: FlashMode = .white
    /// 点いてから消えるまでにかける長さ(点滅の間隔に対する割合)。0 ならフェードせずぱっと消える
    var fade = 0.0

    // MARK: 分割(Segment Flash)
    var segments: SegmentLayout = .quadrants
    var segmentOrder: SegmentOrder = .forward
    /// Fixed のときに光らせる場所(0 始まり)
    var segmentIndex = 0
    /// 反転: 選んだ場所以外にかける(Blackout なら選んだ場所だけが見える)
    var segmentInverted = false

    // MARK: 色相反転(Hue Invert)
    var source: AudioBand = .bass
    /// これより大きい音で反転する 0...1
    var threshold = 0.5

    // MARK: ガラス・歪み
    var glassPattern: GlassPattern = .verticalStrips
    var distortDirection: DistortDirection = .horizontal
    var noiseStyle: NoiseStyle = .grain
    /// 模様・波の細かさ 0...1
    var scale = 0.5
    /// 動く速さ 0...1
    var speed = 0.3

    init(kind: ScreenEffectKind = .flash) {
        self.kind = kind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ScreenEffect()
        kind = try container.decodeIfPresent(ScreenEffectKind.self, forKey: .kind) ?? defaults.kind
        amount = try container.decodeIfPresent(GroundParameter.self, forKey: .amount) ?? defaults.amount
        rate = try container.decodeIfPresent(FlashRate.self, forKey: .rate) ?? defaults.rate
        endRate = try container.decodeIfPresent(FlashRate.self, forKey: .endRate)
        flashMode = try container.decodeIfPresent(FlashMode.self, forKey: .flashMode) ?? defaults.flashMode
        fade = try container.decodeIfPresent(Double.self, forKey: .fade) ?? defaults.fade
        segments = try container.decodeIfPresent(SegmentLayout.self, forKey: .segments) ?? defaults.segments
        segmentOrder = try container.decodeIfPresent(SegmentOrder.self, forKey: .segmentOrder) ?? defaults.segmentOrder
        segmentIndex = try container.decodeIfPresent(Int.self, forKey: .segmentIndex) ?? defaults.segmentIndex
        segmentInverted = try container.decodeIfPresent(Bool.self, forKey: .segmentInverted) ?? defaults.segmentInverted
        source = try container.decodeIfPresent(AudioBand.self, forKey: .source) ?? defaults.source
        threshold = try container.decodeIfPresent(Double.self, forKey: .threshold) ?? defaults.threshold
        glassPattern = try container.decodeIfPresent(GlassPattern.self, forKey: .glassPattern) ?? defaults.glassPattern
        distortDirection = try container.decodeIfPresent(DistortDirection.self, forKey: .distortDirection) ?? defaults.distortDirection
        noiseStyle = try container.decodeIfPresent(NoiseStyle.self, forKey: .noiseStyle) ?? defaults.noiseStyle
        scale = try container.decodeIfPresent(Double.self, forKey: .scale) ?? defaults.scale
        speed = try container.decodeIfPresent(Double.self, forKey: .speed) ?? defaults.speed
    }

    /// タイムラインのリージョンに出す名前
    var label: String {
        switch kind {
        case .flash:
            "Flash \(rateLabel)"
        case .segmentFlash:
            "\(segmentInverted ? "Inverted " : "")\(segments.title) · \(segmentOrder == .fixed ? segments.segmentTitle(segmentIndex) : segmentOrder.title) \(rateLabel)"
        case .hueInvert:
            "Hue Invert · \(source.title)"
        case .glass:
            "Glass · \(glassPattern.title)"
        case .distort:
            "Distort · \(distortDirection.title)"
        case .noise:
            "Noise · \(noiseStyle.title)"
        }
    }

    private var rateLabel: String {
        if let endRate, endRate != rate { return "\(rate.title)→\(endRate.title)" }
        return rate.title
    }

    /// リージョンの中の位置 progress(0...1)での点滅の速さ。終わりの速さがあれば段ごとに上げていく
    func rate(at progress: Double) -> FlashRate {
        guard let endRate, endRate != rate else { return rate }
        let start = Double(rate.rawValue), end = Double(endRate.rawValue)
        let index = Int((start + (end - start) * min(max(progress, 0), 0.9999)).rounded(.down))
        return FlashRate(rawValue: min(max(index, 1), FlashRate.allCases.count - 1)) ?? rate
    }
}

enum ScreenEffectKind: String, Codable, CaseIterable, Identifiable {
    /// 全体の点滅
    case flash
    /// 画面を分割した一部の点滅
    case segmentFlash
    /// 低音などに合わせて色相を反転
    case hueInvert
    /// ガラス越しのように屈折させる
    case glass
    /// 波のように歪める
    case distort
    /// 粒子・砂嵐・グリッチ・VHS
    case noise

    var id: Self { self }
    var title: String {
        switch self {
        case .flash: "Flash"
        case .segmentFlash: "Segment Flash"
        case .hueInvert: "Hue Invert"
        case .glass: "Glass"
        case .distort: "Distort"
        case .noise: "Noise"
        }
    }

    var systemImage: String {
        switch self {
        case .flash: "bolt.fill"
        case .segmentFlash: "square.grid.2x2"
        case .hueInvert: "circle.lefthalf.filled"
        case .glass: "square.stack.3d.down.forward"
        case .distort: "water.waves"
        case .noise: "tv"
        }
    }

    /// シェーダーでの番号(GroundShaders.metal の groundScreenEffect とそろえる)
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// 点滅の速さ(4 分音符 = 1 拍)
enum FlashRate: Int, Codable, CaseIterable, Identifiable {
    case off = 0
    case whole, half, quarter, eighth, sixteenth, thirtySecond, sixtyFourth

    var id: Self { self }

    /// 選べる速さ(Off を除く)
    static var choices: [FlashRate] { allCases.filter { $0 != .off } }

    var title: String {
        switch self {
        case .off: "Off"
        case .whole: "1/1"
        case .half: "1/2"
        case .quarter: "1/4"
        case .eighth: "1/8"
        case .sixteenth: "1/16"
        case .thirtySecond: "1/32"
        case .sixtyFourth: "1/64"
        }
    }

    /// 1 回の点滅の間隔(拍)。Off は nil
    var intervalBeats: Double? {
        switch self {
        case .off: nil
        case .whole: 4
        case .half: 2
        case .quarter: 1
        case .eighth: 0.5
        case .sixteenth: 0.25
        case .thirtySecond: 0.125
        case .sixtyFourth: 0.0625
        }
    }
}

/// 点滅の仕方
enum FlashMode: String, CaseIterable, Identifiable, Codable {
    /// 白く光らせる
    case white
    /// 黒く消す(ブラックアウト)
    case black

    var id: Self { self }
    var title: String {
        switch self {
        case .white: "White"
        case .black: "Blackout"
        }
    }
}

/// 画面の分け方
enum SegmentLayout: String, Codable, CaseIterable, Identifiable {
    case halvesVertical, quadrants, vertical3, vertical4, vertical8, halvesHorizontal, horizontal3, horizontal4

    var id: Self { self }
    var title: String {
        switch self {
        case .halvesVertical: "Left / Right"
        case .quadrants: "Quadrants"
        case .vertical3: "3 Columns"
        case .vertical4: "4 Columns"
        case .vertical8: "8 Columns"
        case .halvesHorizontal: "Top / Bottom"
        case .horizontal3: "3 Rows"
        case .horizontal4: "4 Rows"
        }
    }

    var count: Int {
        switch self {
        case .halvesVertical, .halvesHorizontal: 2
        case .quadrants: 4
        case .vertical3, .horizontal3: 3
        case .vertical4, .horizontal4: 4
        case .vertical8: 8
        }
    }

    /// index 番目の場所(画面の左上が 0,0、右下が 1,1)。
    /// 4 分割は左上 → 右上 → 右下 → 左下(時計回り)、列は左から、行は上から
    func rect(_ index: Int) -> (x: Double, y: Double, width: Double, height: Double) {
        let i = ((index % count) + count) % count
        switch self {
        case .quadrants:
            let cells = [(0.0, 0.0), (0.5, 0.0), (0.5, 0.5), (0.0, 0.5)]
            return (cells[i].0, cells[i].1, 0.5, 0.5)
        case .halvesVertical, .vertical3, .vertical4, .vertical8:
            let w = 1 / Double(count)
            return (Double(i) * w, 0, w, 1)
        case .halvesHorizontal, .horizontal3, .horizontal4:
            let h = 1 / Double(count)
            return (0, Double(i) * h, 1, h)
        }
    }

    func segmentTitle(_ index: Int) -> String {
        let i = ((index % count) + count) % count
        switch self {
        case .quadrants: return ["Top Left", "Top Right", "Bottom Right", "Bottom Left"][i]
        case .halvesVertical: return ["Left", "Right"][i]
        case .halvesHorizontal: return ["Top", "Bottom"][i]
        case .vertical3, .vertical4, .vertical8: return "Column \(i + 1)"
        case .horizontal3, .horizontal4: return "Row \(i + 1)"
        }
    }
}

/// 分割した場所を光らせる順番
enum SegmentOrder: String, Codable, CaseIterable, Identifiable {
    /// 1 か所だけ
    case fixed
    /// 左(上)から順に
    case forward
    /// 右(下)から順に
    case backward
    /// 行って戻る
    case pingPong
    /// ばらばら
    case random

    var id: Self { self }
    var title: String {
        switch self {
        case .fixed: "Fixed"
        case .forward: "Left → Right"
        case .backward: "Right → Left"
        case .pingPong: "Ping-Pong"
        case .random: "Random"
        }
    }

    /// step 回目の点滅で光らせる場所
    func segment(step: Int, count: Int, fixedIndex: Int) -> Int {
        guard count > 0 else { return 0 }
        switch self {
        case .fixed: return fixedIndex
        case .forward: return ((step % count) + count) % count
        case .backward: return count - 1 - ((step % count) + count) % count
        case .pingPong:
            guard count > 1 else { return 0 }
            let period = (count - 1) * 2
            let p = ((step % period) + period) % period
            return p < count ? p : period - p
        case .random:
            // 同じ拍では毎回同じ場所になるよう、step から決める
            var x = UInt64(truncatingIfNeeded: step) &* 0x9E37_79B9_7F4A_7C15
            x ^= x >> 31
            x = x &* 0xBF58_476D_1CE4_E5B9
            x ^= x >> 29
            return Int(x % UInt64(count))
        }
    }
}

/// ガラスの模様
enum GlassPattern: String, Codable, CaseIterable, Identifiable {
    case verticalStrips, horizontalStrips, grid, rings, diagonal, bubbles

    var id: Self { self }
    var title: String {
        switch self {
        case .verticalStrips: "Vertical Strips"
        case .horizontalStrips: "Horizontal Strips"
        case .grid: "Tiles"
        case .rings: "Rings"
        case .diagonal: "Diagonal"
        case .bubbles: "Bubbles"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// ノイズの種類
enum NoiseStyle: String, Codable, CaseIterable, Identifiable {
    case grain, staticNoise, glitch, vhs

    var id: Self { self }
    var title: String {
        switch self {
        case .grain: "Film Grain"
        case .staticNoise: "TV Static"
        case .glitch: "Glitch"
        case .vhs: "VHS"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// 歪ませる向き
enum DistortDirection: String, Codable, CaseIterable, Identifiable {
    case horizontal, vertical, ripple, swirl, liquid, zoom

    var id: Self { self }
    var title: String {
        switch self {
        case .horizontal: "Horizontal Wave"
        case .vertical: "Vertical Wave"
        case .ripple: "Ripple"
        case .swirl: "Swirl"
        case .liquid: "Liquid"
        case .zoom: "Zoom Pulse"
        }
    }
    var shaderIndex: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}
