import AppKit
import CoreText
import Metal

/// その時刻に映す文字 1 つ(濃さはフェードを掛けたもの)
struct LyricLayer: Hashable {
    var text: LyricText
    var opacity: Double
}

/// 歌詞の文字を Core Text で描き、シェーダーが重ねるテクスチャにする。
/// 塗り・縁取りは solid(sRGB・乗算済み)へ、ガラスは glass(rgb = 色、a = 形)へ描く。
/// 同じ内容・同じ大きさなら前に描いたものを使い回す
@MainActor
final class TextRasterizer {
    private let device: MTLDevice
    private(set) var solid: MTLTexture?
    private(set) var glass: MTLTexture?
    /// ガラスの文字があるか
    private(set) var hasGlass = false
    private(set) var hasSolid = false
    private var lastKey: Int?

    init(device: MTLDevice) {
        self.device = device
    }

    /// layers を width × height に描く(変わっていなければ何もしない)
    func update(_ layers: [LyricLayer], width: Int, height: Int) {
        var hasher = Hasher()
        hasher.combine(width)
        hasher.combine(height)
        for layer in layers {
            hasher.combine(layer.text)
            // フェード中に毎コマ描き直しすぎないよう、濃さは 1/128 刻みにする
            hasher.combine(Int((layer.opacity * 128).rounded()))
        }
        let key = hasher.finalize()
        guard key != lastKey else { return }
        lastKey = key

        let visible = layers.filter { $0.opacity > 0.004 && !$0.text.displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let solidLayers = visible.filter { $0.text.style != .glass }
        let glassLayers = visible.filter { $0.text.style == .glass }
        hasSolid = !solidLayers.isEmpty
        hasGlass = !glassLayers.isEmpty
        if hasSolid { solid = draw(solidLayers, into: solid, width: width, height: height) }
        if hasGlass { glass = draw(glassLayers, into: glass, width: width, height: height) }
    }

    // MARK: - 描画

    private func draw(_ layers: [LyricLayer], into existing: MTLTexture?, width: Int, height: Int) -> MTLTexture? {
        let bytesPerRow = width * 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return existing }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSmoothing(false)
        context.setShouldAntialias(true)
        for layer in layers {
            drawText(layer, in: context, width: CGFloat(width), height: CGFloat(height))
        }

        // 前のコマがまだ GPU で使っているかもしれないので、書き換えずに新しく作る
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        let texture = device.makeTexture(descriptor: descriptor) ?? existing
        // CGContext のメモリは上の行から並んでいるので、そのままテクスチャの上から入れる
        if let texture, let data = context.data {
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: bytesPerRow)
        }
        return texture
    }

    private func drawText(_ layer: LyricLayer, in context: CGContext, width: CGFloat, height: CGFloat) {
        let text = layer.text
        let lines = text.displayText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        let color = (RGB(hex: text.colorHex) ?? .white)
        let alpha = CGFloat(min(max(text.opacity * layer.opacity, 0), 1))
        let cgColor = CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: alpha)
        let available = max(width * (1 - 2 * CGFloat(min(max(text.margin, 0), 0.4))), 1)
        let margin = (width - available) / 2

        // Fill Height は大きめの基準の大きさで組み、あとで引き伸ばす
        let fontSize = text.fillsHeight ? height : max(CGFloat(text.size) * height, 1)
        let font = LyricFonts.font(named: text.fontName, size: fontSize)
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(text.tracking) * fontSize,
        ]
        if text.style == .outline {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = CGFloat(max(text.strokeWidth, 0.005) * 100)
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = cgColor
        }
        let ctLines = lines.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attributes)) }

        context.saveGState()
        defer { context.restoreGState() }
        if text.style != .glass, text.shadow > 0 {
            let shadowSize = text.fillsHeight ? height / CGFloat(lines.count) * 0.2 : fontSize
            context.setShadow(offset: CGSize(width: 0, height: -shadowSize * 0.04), blur: shadowSize * 0.18,
                              color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: CGFloat(text.shadow) * alpha))
        }

        if text.fillsHeight {
            // 1 行ずつ、縦の帯いっぱいに引き伸ばす(幅に収まるよう横は詰める)
            let gap = height * 0.02
            let band = (height - gap * CGFloat(lines.count + 1)) / CGFloat(lines.count)
            for (index, line) in ctLines.enumerated() {
                let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                guard bounds.width > 0, bounds.height > 0 else { continue }
                let scaleY = band / bounds.height
                let scaleX = min(available / bounds.width, scaleY)
                let drawnWidth = bounds.width * scaleX
                let x: CGFloat = switch text.alignment {
                case .left: margin
                case .center: (width - drawnWidth) / 2
                case .right: width - margin - drawnWidth
                }
                // 上の行から順に(CG は下が原点)
                let bandBottom = height - gap - band - CGFloat(index) * (band + gap)
                context.saveGState()
                context.translateBy(x: x - bounds.minX * scaleX, y: bandBottom - bounds.minY * scaleY)
                context.scaleBy(x: scaleX, y: scaleY)
                context.textMatrix = .identity
                context.textPosition = .zero
                CTLineDraw(line, context)
                context.restoreGState()
            }
            return
        }

        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let advance = fontSize * CGFloat(max(text.lineSpacing, 0.5))
        let blockHeight = ascent + descent + advance * CGFloat(lines.count - 1)
        let centerY = (1 - CGFloat(min(max(text.verticalPosition, 0), 1))) * height
        // 画面からはみ出さないよう、縦の位置を収める
        let top = min(max(centerY + blockHeight / 2, blockHeight), height)
        for (index, line) in ctLines.enumerated() {
            let lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            // 幅に収まらない行は横だけ縮める
            let squeeze = lineWidth > available ? available / lineWidth : 1
            let drawnWidth = lineWidth * squeeze
            let x: CGFloat = switch text.alignment {
            case .left: margin
            case .center: (width - drawnWidth) / 2
            case .right: width - margin - drawnWidth
            }
            let baseline = top - ascent - advance * CGFloat(index)
            context.saveGState()
            context.translateBy(x: x, y: baseline)
            context.scaleBy(x: squeeze, y: 1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
