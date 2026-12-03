import AppKit
import SwiftUI

/// 右側のレーン領域。トラック見出しと同じ並びでリージョンを置く
struct TrackLaneColumn: View {
    var transport: TransportState
    /// 見えている範囲(内容の座標)。オートメーションの線はこの範囲だけ描く
    let visibleX: ClosedRange<CGFloat>
    let contentWidth: CGFloat
    @Environment(TimelineStore.self) private var timeline

    /// 範囲選択の四角(この列の座標)
    @State private var marquee: CGRect?
    /// Shift を押して範囲選択を始めたときの、元の選択
    @State private var baseSelection: Set<Region.ID> = []

    /// レーンをまたいだ範囲選択の位置を測る座標
    static let space = "lane-column"

    /// トラックの見出しと同じ高さの、リージョンを置かない行
    private var groupRow: some View {
        Color.clear
            .frame(height: TrackMetrics.groupRowHeight(laneHeight: transport.laneHeight))
            .background(Theme.fixtureHeader.opacity(0.25))
            .overlay(alignment: .bottom) { Theme.separator.frame(height: 1) }
            .contentShape(.rect)
            .onTapGesture { timeline.selectedRegionIDs = [] }
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
                    .onChanged(updateMarquee)
                    .onEnded { _ in marquee = nil }
            )
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(timeline.rows) { row in
                groupRow
                if case .track(let track, _) = row, track.isExpanded {
                    ForEach(track.lanes) { lane in
                        LaneRow(
                            track: track, lane: lane, transport: transport, visibleX: visibleX, contentWidth: contentWidth,
                            onMarquee: updateMarquee, onMarqueeEnd: { marquee = nil }
                        )
                        .frame(height: transport.laneHeight)
                    }
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) {
            if let marquee {
                Rectangle()
                    .fill(Theme.accent.opacity(0.15))
                    .overlay(Rectangle().strokeBorder(Theme.accentText.opacity(0.8), lineWidth: 1))
                    .frame(width: marquee.width, height: marquee.height)
                    .offset(x: marquee.minX, y: marquee.minY)
                    .allowsHitTesting(false)
            }
        }
    }

    /// ドラッグした四角に触れているリージョンを選ぶ。Shift を押していれば今の選択に足す
    private func updateMarquee(_ value: DragGesture.Value) {
        if marquee == nil {
            baseSelection = NSEvent.modifierFlags.contains(.shift) ? timeline.selectedRegionIDs : []
        }
        let rect = CGRect(
            x: min(value.startLocation.x, value.location.x), y: min(value.startLocation.y, value.location.y),
            width: abs(value.location.x - value.startLocation.x), height: abs(value.location.y - value.startLocation.y)
        )
        marquee = rect
        timeline.selectedPointIDs = []
        let selected = baseSelection.union(regionIDs(in: rect))
        if selected != timeline.selectedRegionIDs { timeline.selectedRegionIDs = selected }
    }

    /// 表示と同じ並び(グループ行の下にレーン)で位置を計算する
    private func regionIDs(in rect: CGRect) -> Set<Region.ID> {
        let ppb = transport.pixelsPerBeat
        let laneHeight = transport.laneHeight
        var ids: Set<Region.ID> = []
        var y = 0.0
        for row in timeline.rows {
            y += TrackMetrics.groupRowHeight(laneHeight: laneHeight)
            guard case .track(let track, _) = row, track.isExpanded else { continue }
            for lane in track.lanes {
                if rect.maxY >= y, rect.minY <= y + laneHeight {
                    for region in lane.regions {
                        let frame = CGRect(
                            x: region.startBeat * ppb, y: y + RegionMetrics.inset,
                            width: max(6, region.lengthBeats * ppb), height: max(8, laneHeight - RegionMetrics.inset * 2)
                        )
                        if frame.intersects(rect) { ids.insert(region.id) }
                    }
                }
                y += laneHeight
            }
        }
        return ids
    }
}

/// 1 本のレーン(Logic Pro と同じ操作)。
/// 空いている所をドラッグで範囲選択、⌘ + クリックでスナップ 1 つ分、⌘ + ドラッグで引いた長さのリージョンを追加する
private struct LaneRow: View {
    let track: Track
    let lane: Lane
    var transport: TransportState
    let visibleX: ClosedRange<CGFloat>
    let contentWidth: CGFloat
    let onMarquee: (DragGesture.Value) -> Void
    let onMarqueeEnd: () -> Void
    @Environment(TimelineStore.self) private var timeline
    @State private var drawingRegionID: Region.ID?
    /// 空いている所のドラッグが、リージョンを描くもの(⌘)か範囲選択か
    @State private var isDrawing: Bool?

    /// 映像レーンで明るさのオートメーションを編集しているとき
    private var isEditingAutomation: Bool { timeline.showsAutomation && lane.kind == .visual }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(.rect)
                .onTapGesture(coordinateSpace: .local) { location in
                    timeline.targetLaneID = lane.id
                    if NSEvent.modifierFlags.contains(.command) {
                        let start = transport.snapped(location.x / transport.pixelsPerBeat)
                        timeline.addRegion(
                            trackID: track.id, laneID: lane.id,
                            startBeat: start, lengthBeats: transport.snapBeats
                        )
                    } else {
                        timeline.selectedRegionIDs = []
                    }
                }
                .contextMenu {
                    Button("Paste at Playhead") {
                        timeline.targetLaneID = lane.id
                        timeline.paste(at: transport.positionInBeats)
                    }
                    .disabled(!timeline.canPaste)
                }
                .gesture(backgroundDrag)

            // 後から置いたリージョンほど手前に描く
            ForEach(lane.regions.sorted { $0.serial < $1.serial }) { region in
                RegionView(region: region, lane: lane, track: track, transport: transport)
                    .padding(.leading, region.startBeat * transport.pixelsPerBeat)
                    .padding(.top, RegionMetrics.inset)
            }
            .opacity(isEditingAutomation ? 0.45 : 1)
            .allowsHitTesting(!isEditingAutomation)

            // 明るさのオートメーション(Edit Automation 中は点を打てる。点があればいつも線を出す)
            if lane.kind == .visual, isEditingAutomation || !lane.automation.isEmpty {
                AutomationCurveView(
                    target: .brightness(lane.id),
                    points: lane.automation,
                    range: Lane.brightnessRange,
                    emptyValue: 1,
                    color: Theme.brightnessAutomation.opacity(isEditingAutomation ? 1 : 0.5),
                    isEditable: isEditingAutomation,
                    transport: transport,
                    contentWidth: contentWidth,
                    visibleX: visibleX,
                    spaceName: "brightness-\(lane.id)",
                    format: { "Brightness \(Int(($0 * 100).rounded()))%" },
                    quantize: { ($0 * 100).rounded() / 100 },
                    anchorsStart: true,
                    onChange: { timeline.setAutomation($0, laneID: lane.id) }
                )
                .allowsHitTesting(isEditingAutomation)
            }
        }
        .overlay(alignment: .bottom) { Theme.separator.opacity(0.6).frame(height: 1) }
        // リージョンのドラッグはこの座標で測る(動いているリージョン自身の座標だと、移動のたびに基準がずれてちらつく)
        .coordinateSpace(.named(lane.id))
    }

    /// 空いている所のドラッグ。⌘ を押していればリージョンを描き、押していなければ範囲選択
    private var backgroundDrag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(TrackLaneColumn.space))
            .onChanged { value in
                if isDrawing == nil { isDrawing = NSEvent.modifierFlags.contains(.command) }
                if isDrawing == true { draw(value) } else { onMarquee(value) }
            }
            .onEnded { _ in
                if isDrawing == false { onMarqueeEnd() }
                isDrawing = nil
                drawingRegionID = nil
            }
    }

    /// ⌘ + ドラッグした範囲にリージョンを描く(列とレーンは横の位置が同じなので x はそのまま使える)
    private func draw(_ value: DragGesture.Value) {
        let ppb = transport.pixelsPerBeat
        let a = transport.snapped(min(value.startLocation.x, value.location.x) / ppb)
        let b = transport.roundedToSnap(max(value.startLocation.x, value.location.x) / ppb)
        let length = max(transport.snapBeats, b - a)
        if let id = drawingRegionID {
            // スナップで範囲が変わったときだけ更新する(余計な再描画を防ぐ)
            guard let current = timeline.region(id),
                  current.startBeat != a || current.lengthBeats != length else { return }
            timeline.updateRegion(id) { region in
                region.startBeat = a
                region.lengthBeats = length
            }
        } else {
            drawingRegionID = timeline.addRegion(
                trackID: track.id, laneID: lane.id, startBeat: a, lengthBeats: length
            )
        }
    }
}

enum RegionMetrics {
    /// レーンの上下に空ける余白
    static let inset: CGFloat = 3
}

/// レーン上のリージョン。ドラッグで移動、右端で長さ、上の角でフェードを調整する
private struct RegionView: View {
    let region: Region
    let lane: Lane
    let track: Track
    var transport: TransportState
    @Environment(TimelineStore.self) private var timeline

    @State private var dragBase: Region?
    @State private var dragMode: DragMode?

    private enum DragMode {
        case move, resizeStart, resize, fadeIn, fadeOut
    }

    private var width: CGFloat { max(6, region.lengthBeats * transport.pixelsPerBeat) }
    private var height: CGFloat { max(8, transport.laneHeight - RegionMetrics.inset * 2) }
    /// 左右端のつまみ幅。短いリージョンでも移動できる余地を残す
    private var resizeWidth: CGFloat { min(8, width / 3) }
    /// 短い・低いリージョンではフェードのつまみと文字を出さない
    private var showsFadeHandles: Bool { width >= 36 && height >= 18 }
    private var isSelected: Bool { timeline.isSelected(region.id) }
    /// 複数選択して動かすときの、各リージョンの元の位置
    @State private var groupStarts: [Region.ID: Double] = [:]

    private var fill: Color {
        switch region.value {
        case .visual(let patch): patch.isColorless ? Color(hex: 0x111114) : Color(hex: 0x3A3A46)
        case .effect: Theme.effectRegion
        case .text(let text): text.style == .glass ? Color(hex: 0x4A5A6E) : Color(hex: 0x2E2E36)
        }
    }

    /// 映像は 1 枚目のレイヤーの色の並びで表す
    private var effectGradient: LinearGradient? {
        guard let patch = region.visualPatch, !patch.isColorless, let layer = patch.layers.first else { return nil }
        let stops = layer.colors.sorted { $0.position < $1.position }
            .compactMap { stop in Color(hexString: stop.hex).map { Gradient.Stop(color: $0, location: stop.position) } }
        guard stops.count >= 2 else { return nil }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        let fill = fill
        let fadeIn = region.fadeInBeats * transport.pixelsPerBeat
        let fadeOut = region.fadeOutBeats * transport.pixelsPerBeat

        RoundedRectangle(cornerRadius: 4)
            .fill(fill)
            .overlay {
                if let effectGradient {
                    effectGradient.opacity(0.75)
                }
            }
            .overlay {
                Canvas { context, size in
                    let shade = GraphicsContext.Shading.color(.black.opacity(0.35))
                    let line = GraphicsContext.Shading.color(.white.opacity(0.7))
                    if fadeIn > 0 {
                        var area = Path()
                        area.move(to: .zero)
                        area.addLine(to: CGPoint(x: fadeIn, y: 0))
                        area.addLine(to: CGPoint(x: 0, y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: shade)
                        context.stroke(Path { p in
                            p.move(to: CGPoint(x: 0, y: size.height))
                            p.addLine(to: CGPoint(x: fadeIn, y: 0))
                        }, with: line)
                    }
                    if fadeOut > 0 {
                        var area = Path()
                        area.move(to: CGPoint(x: size.width, y: 0))
                        area.addLine(to: CGPoint(x: size.width - fadeOut, y: 0))
                        area.addLine(to: CGPoint(x: size.width, y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: shade)
                        context.stroke(Path { p in
                            p.move(to: CGPoint(x: size.width - fadeOut, y: 0))
                            p.addLine(to: CGPoint(x: size.width, y: size.height))
                        }, with: line)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if height >= 16 {
                    regionLabel
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isLightFill(fill) ? Color.black.opacity(0.8) : Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isSelected ? Color.white : Color.black.opacity(0.4), lineWidth: isSelected ? 1.5 : 0.5)
            }
            .overlay(alignment: .top) {
                if isSelected, showsFadeHandles {
                    HStack {
                        fadeHandle
                        Spacer(minLength: 0)
                        fadeHandle
                    }
                    .padding(2)
                }
            }
            .overlay(alignment: .trailing) {
                Color.clear
                    .frame(width: resizeWidth)
                    .contentShape(.rect)
                    .pointerStyle(.frameResize(position: .trailing))
            }
            .overlay(alignment: .leading) {
                Color.clear
                    .frame(width: resizeWidth)
                    .contentShape(.rect)
                    .pointerStyle(.frameResize(position: .leading))
            }
            .clipShape(.rect(cornerRadius: 4))
            .frame(width: width, height: height)
            .contentShape(.rect)
            .gesture(dragGesture)
            .onTapGesture(count: 2) {
                timeline.select(region.id)
                timeline.editingRegionID = region.id
            }
            .onTapGesture {
                let modifiers = NSEvent.modifierFlags
                timeline.select(region.id, extending: modifiers.contains(.shift) || modifiers.contains(.command))
            }
            .popover(isPresented: isEditing, arrowEdge: .bottom) {
                RegionEditor(regionID: region.id, kind: lane.kind)
                    .environment(timeline)
                    .environment(transport)
            }
            .contextMenu {
                Button("Edit…") { timeline.editingRegionID = region.id }
                Divider()
                Button("Copy") { selectForMenu(); timeline.copySelection() }
                Button("Cut") { selectForMenu(); timeline.cutSelection() }
                Button("Duplicate") { selectForMenu(); timeline.duplicateSelection() }
                Divider()
                Button("Set Cycle to Region") {
                    selectForMenu()
                    if let range = timeline.selectionRange {
                        transport.cycleStartBeat = range.lowerBound
                        transport.cycleEndBeat = range.upperBound
                        transport.isCycleEnabled = true
                    }
                }
                Divider()
                Button("Delete", role: .destructive) { selectForMenu(); timeline.deleteSelectedRegions() }
            }
            .help("Drag to move · Drag an edge to resize · Drag a top corner to fade · Double-click to edit · Shift-click to add to the selection")
    }

    /// 右クリックしたリージョンが選択に入っていなければ、それだけを選ぶ
    private func selectForMenu() {
        if !isSelected { timeline.select(region.id) }
    }

    @ViewBuilder
    private var regionLabel: some View {
        switch region.value {
        case .visual(let patch):
            Label(patch.label, systemImage: "sparkles.tv")
                .shadow(color: .black.opacity(0.7), radius: 1.5)
        case .effect(let effect):
            Label(effect.label, systemImage: effect.kind.systemImage)
                .shadow(color: .black.opacity(0.7), radius: 1.5)
        case .text(let text):
            Label(region.value.label, systemImage: text.fillsHeight ? "textformat.size.larger" : "textformat")
                .foregroundStyle(Color(hexString: text.colorHex) ?? .white)
                .shadow(color: .black.opacity(0.7), radius: 1.5)
        }
    }

    private var fadeHandle: some View {
        Circle()
            .fill(Color.white)
            .frame(width: 7, height: 7)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 0.5))
    }

    private var isEditing: Binding<Bool> {
        Binding(
            get: { MainActor.assumeIsolated { timeline.editingRegionID == region.id } },
            set: { isPresented in
                MainActor.assumeIsolated {
                    if !isPresented, timeline.editingRegionID == region.id { timeline.editingRegionID = nil }
                }
            }
        )
    }

    private func isLightFill(_ color: Color) -> Bool {
        false
    }

    private func mode(at location: CGPoint) -> DragMode {
        if showsFadeHandles, location.y < 12 {
            if location.x < 12 { return .fadeIn }
            if location.x > width - 12 { return .fadeOut }
        }
        if location.x > width - resizeWidth { return .resize }
        if location.x < resizeWidth { return .resizeStart }
        return .move
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(lane.id))
            .onChanged { value in
                if dragBase == nil {
                    dragBase = region
                    // レーン上の位置をリージョン内の位置に直して、どこをつかんだかを判定する
                    let local = CGPoint(
                        x: value.startLocation.x - region.startBeat * transport.pixelsPerBeat,
                        y: value.startLocation.y - RegionMetrics.inset
                    )
                    dragMode = mode(at: local)
                    if !isSelected { timeline.select(region.id) }
                    // 複数選択中に動かすときは、選択したリージョンをまとめて動かす
                    groupStarts = dragMode == .move && timeline.selectedRegionIDs.count > 1
                        ? Dictionary(uniqueKeysWithValues: timeline.selectedRegions.map { ($0.region.id, $0.region.startBeat) })
                        : [:]
                }
                guard let base = dragBase, let mode = dragMode else { return }
                let delta = value.translation.width / transport.pixelsPerBeat
                let snap = transport.snapBeats
                let snappedStart = max(0, transport.roundedToSnap(base.startBeat + delta))
                let snappedEnd = transport.roundedToSnap(base.endBeat + delta)

                var r = region
                switch mode {
                case .move where !groupStarts.isEmpty:
                    // 一番前のリージョンが 0 より前に出ないようにずらす量を揃える
                    let earliest = groupStarts.values.min() ?? 0
                    let shift = max(-earliest, snappedStart - base.startBeat)
                    guard shift != (region.startBeat - base.startBeat) else { return }
                    for (id, start) in groupStarts {
                        timeline.updateRegion(id) { $0.startBeat = start + shift }
                    }
                    return
                case .move:
                    r.startBeat = snappedStart
                case .resizeStart:
                    // 終わりを固定して頭を詰める・伸ばす
                    r.startBeat = min(max(0, snappedStart), base.endBeat - snap)
                    r.lengthBeats = base.endBeat - r.startBeat
                    r.fadeInBeats = min(r.fadeInBeats, r.lengthBeats)
                    r.fadeOutBeats = min(r.fadeOutBeats, r.lengthBeats - r.fadeInBeats)
                case .resize:
                    r.lengthBeats = max(snap, snappedEnd - base.startBeat)
                    r.fadeInBeats = min(r.fadeInBeats, r.lengthBeats)
                    r.fadeOutBeats = min(r.fadeOutBeats, r.lengthBeats - r.fadeInBeats)
                case .fadeIn:
                    r.fadeInBeats = min(max(0, base.fadeInBeats + delta), r.lengthBeats - r.fadeOutBeats)
                case .fadeOut:
                    r.fadeOutBeats = min(max(0, base.fadeOutBeats - delta), r.lengthBeats - r.fadeInBeats)
                }
                // スナップで位置が変わらないときは更新しない(余計な再描画を防ぐ)
                if r != region {
                    timeline.updateRegion(region.id) { $0 = r }
                }
            }
            .onEnded { _ in
                dragBase = nil
                dragMode = nil
                groupStarts = [:]
            }
    }
}
