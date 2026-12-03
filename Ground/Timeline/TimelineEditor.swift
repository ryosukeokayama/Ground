import SwiftUI

enum TimelineMetrics {
    static let headerWidth: CGFloat = 220
    static let rulerHeight: CGFloat = 34
    static let tempoTrackHeight: CGFloat = 68
    static let flashTrackHeight: CGFloat = 68
    static let audioTrackHeight: CGFloat = 64
}

/// ルーラー・曲・テンポ・点滅(Flash)・トラック(映像と歌詞)を並べたタイムライン本体
struct TimelineEditor: View {
    var transport: TransportState
    @Environment(TimelineStore.self) private var timeline
    @Environment(AudioTrack.self) private var audio
    @Environment(ProjectStore.self) private var project

    /// レーン領域のスクロール位置。ルーラーとトラック見出しをこれに合わせて動かす
    @State private var scrollOffset: CGPoint = .zero
    @State private var viewportWidth: CGFloat = 0
    @State private var scrollPosition = ScrollPosition()

    private var totalBeats: Int { transport.barCount * transport.beatsPerBar }
    private var contentWidth: CGFloat { CGFloat(totalBeats) * transport.pixelsPerBeat }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                trackControls
                AudioHeader(audio: audio)
                    .frame(height: TimelineMetrics.audioTrackHeight)
                tempoHeader
                flashHeader
                trackHeaderArea
            }
            .frame(width: TimelineMetrics.headerWidth)
            .overlay(alignment: .trailing) { Theme.separator.frame(width: 1) }

            VStack(spacing: 0) {
                // ルーラーとテンポトラックは表示幅のまま、スクロール量だけずらして描く
                BarRuler(transport: transport, totalBeats: totalBeats, xOffset: scrollOffset.x)
                    .frame(height: TimelineMetrics.rulerHeight)
                AudioLane(transport: transport, audio: audio, totalBeats: totalBeats, xOffset: scrollOffset.x)
                    .frame(height: TimelineMetrics.audioTrackHeight)
                TempoLane(transport: transport, totalBeats: totalBeats, xOffset: scrollOffset.x)
                    .frame(height: TimelineMetrics.tempoTrackHeight)
                FlashLane(transport: transport, totalBeats: totalBeats, xOffset: scrollOffset.x)
                    .frame(height: TimelineMetrics.flashTrackHeight)

                ScrollView([.horizontal, .vertical]) {
                    TrackLaneColumn(
                        transport: transport,
                        visibleX: scrollOffset.x...(scrollOffset.x + max(viewportWidth, 1)),
                        contentWidth: contentWidth
                    )
                        .frame(width: contentWidth, alignment: .topLeading)
                }
                .scrollPosition($scrollPosition)
                .onScrollGeometryChange(for: CGPoint.self) { geometry in
                    geometry.contentOffset
                } action: { _, offset in
                    scrollOffset = offset
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.containerSize.width
                } action: { _, width in
                    viewportWidth = width
                }
                .background {
                    BeatGrid(transport: transport, totalBeats: totalBeats, xOffset: scrollOffset.x)
                }
                .focusable()
                .focusEffectDisabled()
                .onDeleteCommand { timeline.deleteSelection(transport: transport) }
            }
            .background(Theme.lane)
            .background(TimelineInputMonitor(transport: transport, timeline: timeline, onZoom: zoom, project: project))
            .overlay(alignment: .topLeading) {
                Playhead()
                    .offset(x: transport.positionInBeats * transport.pixelsPerBeat - scrollOffset.x - Playhead.handleSize / 2)
            }
            .clipped()
            .contentShape(.rect)
        }
    }

    /// カーソルの下にある位置が動かないよう、ズームに合わせてスクロール位置をずらす
    private func zoom(_ request: TimelineZoom) {
        let offset = scrollOffset
        var target = offset
        switch request.axis {
        case .horizontal:
            let before = transport.pixelsPerBeat
            transport.zoomHorizontally(by: request.factor)
            let ratio = transport.pixelsPerBeat / before
            target.x = max(0, (offset.x + request.anchor.x) * ratio - request.anchor.x)
        case .vertical:
            // ルーラー・オーディオ・テンポ・点滅の下からがトラックの領域
            let lanesTop = TimelineMetrics.rulerHeight + TimelineMetrics.audioTrackHeight + TimelineMetrics.tempoTrackHeight
                + TimelineMetrics.flashTrackHeight
            let anchorY = max(0, request.anchor.y - lanesTop)
            let before = transport.laneHeight
            transport.zoomVertically(by: request.factor)
            let ratio = transport.laneHeight / before
            target.y = max(0, (offset.y + anchorY) * ratio - anchorY)
        }
        guard target != offset else { return }
        // 次のズームの計算に使えるよう先に覚え、内容の大きさが変わってからスクロールする
        scrollOffset = target
        DispatchQueue.main.async {
            scrollPosition.scrollTo(point: target)
        }
    }

    private var trackControls: some View {
        HStack {
            Menu {
                Button("Add Visual Track", systemImage: "sparkles.tv") { timeline.addTrack(kind: .visual) }
                Button("Add Lyrics Track", systemImage: "textformat") { timeline.addTrack(kind: .text) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 22)
                    .background(Theme.control, in: .rect(cornerRadius: 4))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Add Track")
            Spacer()
            Text("Bars / Beats")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 12)
        .frame(height: TimelineMetrics.rulerHeight)
        .background(Theme.trackControls)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }

    private var tempoHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Tempo", systemImage: "pin.fill")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(transport.currentTempo, format: .number.precision(.fractionLength(2)))
                    .font(.system(size: 12, design: .monospaced))
            }
            Text(transport.tempoPoints.isEmpty ? "Double-click the lane to automate" : "\(transport.tempoPoints.count) points")
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 12)
        .frame(height: TimelineMetrics.tempoTrackHeight)
        .background(Theme.tempoHeader)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
    }

    private var flashHeader: some View {
        @Bindable var transport = transport
        let rate = transport.flashRate(at: transport.positionInBeats)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Flash", systemImage: "bolt.fill")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(rate.title)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(rate == .off ? Theme.secondaryText : Theme.text)
            }
            HStack(spacing: 6) {
                Picker("Mode", selection: $transport.flashMode) {
                    ForEach(FlashMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .fixedSize()
                Slider(value: $transport.flashStrength, in: 0...1)
                    .controlSize(.mini)
                    .help("Flash strength")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: TimelineMetrics.flashTrackHeight)
        .background(Theme.tempoHeader)
        .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
        .help("Double-click the lane to add a point. Drag it up to flash faster: Off → 1/1 → 1/2 … 1/64.")
    }

    private var trackHeaderArea: some View {
        Theme.trackListBackground
            .overlay(alignment: timeline.tracks.isEmpty ? .center : .top) {
                if timeline.tracks.isEmpty {
                    VStack(spacing: 6) {
                        Text("No Tracks")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Click + to add a visual or lyrics track")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondaryText)
                    }
                } else {
                    TrackHeaderColumn(transport: transport)
                        .offset(y: -scrollOffset.y)
                }
            }
            // はみ出した部分は見えなくてもクリックを受けてしまうので、受ける範囲も枠の中に限る
            .clipped()
            .contentShape(.rect)
    }
}

/// 小節番号・拍の目盛り・サイクル範囲。下の段のクリック・ドラッグで再生ヘッドを移動する。
/// 上の段(サイクルの帯)はドラッグで範囲を作る・動かす・端を伸縮、クリックでサイクルのオン・オフ。
/// 見えている範囲だけを描く(xOffset はスクロール量)ので、大きく拡大しても重くならない
private struct BarRuler: View {
    var transport: TransportState
    let totalBeats: Int
    var xOffset: CGFloat

    /// サイクルの帯の高さ
    private static let cycleStripHeight: CGFloat = 15
    private static let cycleEdgeWidth: CGFloat = 6

    private enum DragMode {
        case playhead
        case createCycle(anchor: Double)
        case moveCycle(start: Double, end: Double)
        case resizeCycleStart
        case resizeCycleEnd
    }

    @State private var dragMode: DragMode?

    var body: some View {
        let grid = GridSpec(transport: transport, totalBeats: totalBeats)
        let xOffset = xOffset

        Canvas { context, size in
            let ppb = grid.pixelsPerBeat

            // サイクル範囲(オフのときは薄く表示)
            let cycleRect = CGRect(
                x: grid.cycle.lowerBound * ppb - xOffset, y: 1,
                width: (grid.cycle.upperBound - grid.cycle.lowerBound) * ppb, height: 13
            )
            context.fill(
                Path(roundedRect: cycleRect, cornerRadius: 2),
                with: .color(Theme.cycle.opacity(grid.isCycleEnabled ? 1 : 0.3))
            )
            if grid.isCycleEnabled {
                let startBar = Int(grid.cycle.lowerBound) / grid.beatsPerBar + 1
                let endBar = Int(grid.cycle.upperBound) / grid.beatsPerBar + 1
                context.draw(
                    Text("Cycle \(startBar)–\(endBar)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.75)),
                    at: CGPoint(x: max(cycleRect.minX, 0) + 6, y: cycleRect.midY),
                    anchor: .leading
                )
            }

            // 拍より細かい目盛り(拡大したときだけ)
            if let division = grid.subdivision {
                let visible = grid.visibleBeats(xOffset: xOffset, width: size.width)
                var step = (visible.lowerBound / division).rounded(.down) * division
                while step <= visible.upperBound {
                    if step.truncatingRemainder(dividingBy: 1) != 0 {
                        context.fill(
                            Path(CGRect(x: step * ppb - xOffset, y: size.height - 3, width: 1, height: 3)),
                            with: .color(Theme.secondaryText.opacity(0.25))
                        )
                    }
                    step += division
                }
            }

            let showsBeatNumbers = ppb >= 40
            for beat in grid.visibleWholeBeats(xOffset: xOffset, width: size.width) {
                let x = CGFloat(beat) * ppb - xOffset
                let isBar = beat % grid.beatsPerBar == 0
                let tickTop: CGFloat = isBar ? 17 : size.height - 6
                context.fill(
                    Path(CGRect(x: x, y: tickTop, width: 1, height: size.height - tickTop)),
                    with: .color(Theme.secondaryText.opacity(isBar ? 0.6 : 0.4))
                )
                let bar = beat / grid.beatsPerBar + 1
                if isBar {
                    context.draw(
                        Text("\(bar)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.text),
                        at: CGPoint(x: x + 4, y: 24),
                        anchor: .leading
                    )
                } else if showsBeatNumbers {
                    context.draw(
                        Text("\(bar).\(beat % grid.beatsPerBar + 1)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.secondaryText),
                        at: CGPoint(x: x + 3, y: 24),
                        anchor: .leading
                    )
                }
            }
            context.fill(
                Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
                with: .color(Theme.separator)
            )
        }
        .background(Theme.trackControls)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged(dragChanged)
                .onEnded(dragEnded)
        )
        .help("Drag the top strip to set the cycle range · Click it to turn Cycle on or off (C)")
    }

    private func beat(atX x: CGFloat) -> Double {
        max(0, (x + xOffset) / transport.pixelsPerBeat)
    }

    private func dragChanged(_ value: DragGesture.Value) {
        let ppb = transport.pixelsPerBeat
        if dragMode == nil {
            if value.startLocation.y > Self.cycleStripHeight {
                dragMode = .playhead
            } else {
                let startX = transport.cycleStartBeat * ppb - xOffset
                let endX = transport.cycleEndBeat * ppb - xOffset
                let x = value.startLocation.x
                if abs(x - startX) <= Self.cycleEdgeWidth {
                    dragMode = .resizeCycleStart
                } else if abs(x - endX) <= Self.cycleEdgeWidth {
                    dragMode = .resizeCycleEnd
                } else if x > startX, x < endX {
                    dragMode = .moveCycle(start: transport.cycleStartBeat, end: transport.cycleEndBeat)
                } else {
                    dragMode = .createCycle(anchor: transport.roundedToSnap(beat(atX: x)))
                }
            }
        }

        let current = transport.roundedToSnap(beat(atX: value.location.x))
        let minimum = transport.snapBeats
        switch dragMode {
        case .playhead:
            transport.isScrubbing = true
            transport.positionInBeats = transport.snapped(beat(atX: value.location.x))
        case .createCycle(let anchor):
            guard abs(value.translation.width) > 2, abs(current - anchor) >= minimum else { return }
            transport.cycleStartBeat = min(anchor, current)
            transport.cycleEndBeat = max(anchor, current)
            transport.isCycleEnabled = true
        case .moveCycle(let start, let end):
            let shift = max(-start, transport.roundedToSnap(value.translation.width / ppb))
            transport.cycleStartBeat = start + shift
            transport.cycleEndBeat = end + shift
        case .resizeCycleStart:
            transport.cycleStartBeat = min(current, transport.cycleEndBeat - minimum)
        case .resizeCycleEnd:
            transport.cycleEndBeat = max(current, transport.cycleStartBeat + minimum)
        case nil:
            break
        }
    }

    private func dragEnded(_ value: DragGesture.Value) {
        // 帯をクリックしただけ(動かしていない)ならサイクルを切り替える
        if case .moveCycle = dragMode, abs(value.translation.width) < 2 {
            transport.isCycleEnabled.toggle()
        }
        dragMode = nil
        transport.isScrubbing = false
    }
}

/// テンポトラック。現在はテンポ一定の線のみ(テンポのオートメーションは MVP 4)
/// テンポのオートメーション。空いている所をダブルクリックで BPM の点を打つ
private struct TempoLane: View {
    var transport: TransportState
    let totalBeats: Int
    var xOffset: CGFloat

    static let bpmRange: ClosedRange<Double> = 40...240

    var body: some View {
        let grid = GridSpec(transport: transport, totalBeats: totalBeats)
        let xOffset = xOffset
        let contentWidth = CGFloat(totalBeats) * transport.pixelsPerBeat

        GeometryReader { geometry in
            Canvas { context, size in
                grid.draw(in: &context, size: size, xOffset: xOffset)
                context.fill(
                    Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
                    with: .color(Theme.separator)
                )
            }
            // 大きな幅の View は overlay に入れて、親の幅を広げないようにする
            .overlay(alignment: .topLeading) {
                AutomationCurveView(
                    target: .tempo,
                    points: transport.tempoPoints,
                    range: Self.bpmRange,
                    emptyValue: transport.bpm,
                    color: Theme.tempoLine,
                    isEditable: true,
                    transport: transport,
                    contentWidth: contentWidth,
                    visibleX: xOffset...(xOffset + geometry.size.width),
                    spaceName: "tempo-lane",
                    format: { "\(Self.bpmText($0)) BPM" },
                    quantize: { ($0 * 2).rounded() / 2 },
                    anchorsStart: true,
                    onChange: { transport.tempoPoints = $0 }
                )
                .frame(height: geometry.size.height - 1)
                .offset(x: -xOffset)
            }
            .clipped()
            .contentShape(.rect)
        }
    }

    private static func bpmText(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

/// 点滅の速さのオートメーション。0 = Off で、上へ上げるほど速くなる(1/1 → 1/2 → … → 1/64)。
/// 線は常に表示し、空いている所をダブルクリックで点を打つ
private struct FlashLane: View {
    var transport: TransportState
    let totalBeats: Int
    var xOffset: CGFloat

    var body: some View {
        let grid = GridSpec(transport: transport, totalBeats: totalBeats)
        let xOffset = xOffset
        let contentWidth = CGFloat(totalBeats) * transport.pixelsPerBeat

        GeometryReader { geometry in
            Canvas { context, size in
                grid.draw(in: &context, size: size, xOffset: xOffset)
                // 段ごとの薄い横線
                let steps = Int(FlashRate.range.upperBound)
                let inset: CGFloat = 6
                for step in 1...steps {
                    let y = inset + (size.height - 1 - inset * 2) * (1 - CGFloat(step) / CGFloat(steps))
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Color.white.opacity(0.03)))
                }
                context.fill(
                    Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
                    with: .color(Theme.separator)
                )
            }
            .overlay(alignment: .topLeading) {
                AutomationCurveView(
                    target: .flash,
                    points: transport.flashPoints,
                    range: FlashRate.range,
                    emptyValue: 0,
                    color: Theme.flashLine,
                    isEditable: true,
                    transport: transport,
                    contentWidth: contentWidth,
                    visibleX: xOffset...(xOffset + geometry.size.width),
                    spaceName: "flash-lane",
                    format: { "Flash \(FlashRate(automationValue: $0.rounded()).title)" },
                    quantize: { $0.rounded() },
                    anchorsStart: true,
                    onChange: { transport.flashPoints = TimelineStore.flashPoints($0) }
                )
                .frame(height: geometry.size.height - 1)
                .offset(x: -xOffset)
            }
            .clipped()
            .contentShape(.rect)
        }
    }
}

/// トラック領域の拍グリッド
private struct BeatGrid: View {
    var transport: TransportState
    let totalBeats: Int
    var xOffset: CGFloat

    var body: some View {
        let grid = GridSpec(transport: transport, totalBeats: totalBeats)
        let xOffset = xOffset
        Canvas { context, size in
            grid.draw(in: &context, size: size, xOffset: xOffset)
        }
    }
}

/// Canvas に渡すグリッドの描画条件(描画中に TransportState を直接読まないよう値で持つ)
private struct GridSpec {
    var pixelsPerBeat: Double
    var beatsPerBar: Int
    var totalBeats: Int
    var cycle: ClosedRange<Double>
    var isCycleEnabled: Bool

    @MainActor
    init(transport: TransportState, totalBeats: Int) {
        pixelsPerBeat = transport.pixelsPerBeat
        beatsPerBar = transport.beatsPerBar
        self.totalBeats = totalBeats
        cycle = transport.cycleStartBeat...max(transport.cycleStartBeat, transport.cycleEndBeat)
        isCycleEnabled = transport.isCycleEnabled
    }

    /// 拡大したときに描く拍より細かい間隔(拍単位)。目盛りが 10pt 未満に詰まる場合は描かない
    var subdivision: Double? {
        [1.0 / 16, 1.0 / 8, 1.0 / 4, 1.0 / 2].first { $0 * pixelsPerBeat >= 10 }
    }

    func visibleBeats(xOffset: CGFloat, width: CGFloat) -> ClosedRange<Double> {
        let first = max(0, Double(xOffset) / pixelsPerBeat)
        let last = min(Double(totalBeats), Double(xOffset + width) / pixelsPerBeat)
        return first...max(first, last)
    }

    func visibleWholeBeats(xOffset: CGFloat, width: CGFloat) -> ClosedRange<Int> {
        let visible = visibleBeats(xOffset: xOffset, width: width)
        let first = Int(visible.lowerBound.rounded(.down))
        return first...max(first, min(totalBeats, Int(visible.upperBound.rounded(.up))))
    }

    /// 小節線・拍線(拡大時は細かい線も)とサイクル範囲の色付けを描く。見えている範囲だけを描く
    func draw(in context: inout GraphicsContext, size: CGSize, xOffset: CGFloat = 0) {
        if isCycleEnabled {
            context.fill(
                Path(CGRect(
                    x: cycle.lowerBound * pixelsPerBeat - xOffset, y: 0,
                    width: (cycle.upperBound - cycle.lowerBound) * pixelsPerBeat, height: size.height
                )),
                with: .color(Theme.cycle.opacity(0.08))
            )
        }
        if let division = subdivision {
            let visible = visibleBeats(xOffset: xOffset, width: size.width)
            var step = (visible.lowerBound / division).rounded(.down) * division
            while step <= visible.upperBound {
                if step.truncatingRemainder(dividingBy: 1) != 0 {
                    context.fill(
                        Path(CGRect(x: step * pixelsPerBeat - xOffset, y: 0, width: 1, height: size.height)),
                        with: .color(Color.white.opacity(0.018))
                    )
                }
                step += division
            }
        }
        for beat in visibleWholeBeats(xOffset: xOffset, width: size.width) {
            let isBar = beat % beatsPerBar == 0
            context.fill(
                Path(CGRect(x: CGFloat(beat) * pixelsPerBeat - xOffset, y: 0, width: 1, height: size.height)),
                with: .color(Color.white.opacity(isBar ? 0.09 : 0.035))
            )
        }
    }
}

/// 再生ヘッド(赤い線と、ルーラー上のつまみ)
private struct Playhead: View {
    static let handleSize: CGFloat = 9

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Theme.playhead)
                .frame(width: 1.5)
                .padding(.top, 15)
            Circle()
                .fill(Theme.playhead)
                .frame(width: Self.handleSize, height: Self.handleSize)
                .padding(.top, 11)
        }
        .frame(width: Self.handleSize)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}
