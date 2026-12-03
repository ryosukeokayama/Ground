import AppKit
import SwiftUI

/// オートメーションの線と点。タイムラインの内容の座標(x = 拍 × 1 拍の幅)で並べる。
/// 空いている所をダブルクリックで点を追加、ドラッグで範囲選択。点はクリックで選択(Shift / ⌘ で追加)、
/// ドラッグで移動(選んだ点はまとめて)、ダブルクリックで削除、右クリックでつなぎ方を変える
struct AutomationCurveView: View {
    /// コピー・ペーストや選択の対象としての、この線
    let target: AutomationTarget
    let points: [AutomationPoint]
    let range: ClosedRange<Double>
    /// 点がないときに引く横線の値
    let emptyValue: Double
    let color: Color
    let isEditable: Bool
    var transport: TransportState
    let contentWidth: CGFloat
    /// 見えている範囲(内容の座標)。線はこの範囲だけ描く
    let visibleX: ClosedRange<CGFloat>
    let spaceName: String
    let format: (Double) -> String
    /// ドラッグ中の値の丸め
    let quantize: (Double) -> Double
    /// 最初の点を打つとき、それより前の値を保つために頭(0 拍)にも点を置く
    var anchorsStart = false
    let onChange: ([AutomationPoint]) -> Void

    @Environment(TimelineStore.self) private var timeline
    @State private var draggingID: AutomationPoint.ID?
    /// まとめて動かすときの、動かし始めの点
    @State private var dragBase: [AutomationPoint]?
    @State private var marquee: CGRect?
    @State private var baseSelection: Set<AutomationPoint.ID> = []

    private static let inset: CGFloat = 6
    private static let handleSize: CGFloat = 9

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                if isEditable {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture(count: 2, coordinateSpace: .local) { location in
                            timeline.focusAutomation(target)
                            addPoint(at: location, height: height)
                        }
                        .onTapGesture {
                            timeline.focusAutomation(target)
                            timeline.selectedPointIDs = []
                        }
                        .gesture(marqueeGesture(height: height))
                }
                curve(height: height)
                    .allowsHitTesting(false)
                if isEditable {
                    ForEach(points) { point in
                        handle(point, height: height)
                    }
                }
                if let marquee {
                    Rectangle()
                        .fill(Theme.accent.opacity(0.15))
                        .overlay(Rectangle().strokeBorder(Theme.accentText.opacity(0.8), lineWidth: 1))
                        .frame(width: marquee.width, height: marquee.height)
                        .offset(x: marquee.minX, y: marquee.minY)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(.named(spaceName))
        }
        .frame(width: contentWidth)
    }

    // MARK: - 描画

    private func curve(height: CGFloat) -> some View {
        let points = points
        let emptyValue = emptyValue
        let origin = visibleX.lowerBound
        let width = visibleX.upperBound - visibleX.lowerBound
        let ppb = transport.pixelsPerBeat
        let contentWidth = contentWidth
        let color = color
        let lineWidth: CGFloat = isEditable ? 1.5 : 1
        let range = range
        let y = { (value: Double) in Self.y(for: value, range: range, height: height) }

        return Canvas { context, _ in
            var path = Path()
            if let first = points.first {
                path.move(to: CGPoint(x: -origin, y: y(first.value)))
                for (a, b) in zip(points, points.dropFirst()) {
                    let x0 = a.beat * ppb - origin, x1 = b.beat * ppb - origin
                    path.addLine(to: CGPoint(x: x0, y: y(a.value)))
                    switch a.curve {
                    case .linear:
                        path.addLine(to: CGPoint(x: x1, y: y(b.value)))
                    case .step:
                        path.addLine(to: CGPoint(x: x1, y: y(a.value)))
                        path.addLine(to: CGPoint(x: x1, y: y(b.value)))
                    case .smooth:
                        for i in 1...24 {
                            let t = Double(i) / 24
                            path.addLine(to: CGPoint(x: x0 + (x1 - x0) * t, y: y(a.curve.interpolate(a.value, b.value, t))))
                        }
                    }
                }
                if let last = points.last {
                    path.addLine(to: CGPoint(x: last.beat * ppb - origin, y: y(last.value)))
                    path.addLine(to: CGPoint(x: contentWidth - origin, y: y(last.value)))
                }
            } else {
                path.move(to: CGPoint(x: -origin, y: y(emptyValue)))
                path.addLine(to: CGPoint(x: contentWidth - origin, y: y(emptyValue)))
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
        .frame(width: max(1, width), height: height)
        .offset(x: origin)
    }

    private func handle(_ point: AutomationPoint, height: CGFloat) -> some View {
        let isDragging = draggingID == point.id
        let isSelected = timeline.isPointSelected(point.id, in: target)
        return Circle()
            .fill(isDragging || isSelected ? Color.white : color)
            .overlay(Circle().strokeBorder(isSelected ? Theme.accent : Color.black.opacity(0.6), lineWidth: isSelected ? 2 : 0.5))
            .frame(width: Self.handleSize, height: Self.handleSize)
            .padding(4)
            .contentShape(.rect)
            .overlay(alignment: .bottom) {
                if isDragging {
                    Text(format(point.value))
                        .font(.system(size: 10, design: .monospaced))
                        .padding(.horizontal, 4)
                        .background(Color.black.opacity(0.7), in: .rect(cornerRadius: 3))
                        .fixedSize()
                        .offset(y: -Self.handleSize - 6)
                }
            }
            .onTapGesture(count: 2) { remove(point.id) }
            .onTapGesture {
                let modifiers = NSEvent.modifierFlags
                var ids: Set<AutomationPoint.ID> = timeline.pointTarget == target ? timeline.selectedPointIDs : []
                if modifiers.contains(.shift) || modifiers.contains(.command) {
                    if ids.contains(point.id) { ids.remove(point.id) } else { ids.insert(point.id) }
                } else {
                    ids = [point.id]
                }
                timeline.selectPoints(ids, in: target)
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(spaceName))
                    .onChanged { value in
                        if draggingID == nil {
                            draggingID = point.id
                            if !timeline.isPointSelected(point.id, in: target) { timeline.selectPoints([point.id], in: target) }
                            dragBase = points
                        }
                        let newBeat = max(0, transport.roundedToSnap(value.location.x / transport.pixelsPerBeat))
                        let newValue = quantize(self.value(forY: value.location.y, height: height))
                        moveSelection(dragged: point.id, toBeat: newBeat, value: newValue)
                    }
                    .onEnded { _ in
                        draggingID = nil
                        dragBase = nil
                    }
            )
            .contextMenu {
                Picker("Curve to Next Point", selection: Binding(
                    get: { point.curve },
                    set: { curve in
                        var changed = point
                        changed.curve = curve
                        replace(changed)
                    }
                )) {
                    ForEach(AutomationCurve.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                }
                Button("Delete Point", role: .destructive) { remove(point.id) }
            }
            .help("\(format(point.value)) · Drag to move · Double-click to delete · Right-click to change the curve")
            .position(x: point.beat * transport.pixelsPerBeat, y: y(for: point.value, height: height))
    }

    // MARK: - 編集

    private func addPoint(at location: CGPoint, height: CGFloat) {
        let beat = max(0, transport.roundedToSnap(location.x / transport.pixelsPerBeat))
        var updated = points
        // 最初の点を途中に打ったときは、それまでの値を頭に残す
        if anchorsStart, points.isEmpty, beat > 0 {
            updated.append(AutomationPoint(beat: 0, value: emptyValue, curve: .step))
        }
        updated.removeAll { abs($0.beat - beat) < 1e-9 }
        updated.append(AutomationPoint(beat: beat, value: quantize(value(forY: location.y, height: height)), curve: timeline.defaultCurve))
        onChange(updated.sortedByBeat)
    }

    /// つかんだ点を動かした分だけ、選んでいる点をまとめて動かす
    private func moveSelection(dragged id: AutomationPoint.ID, toBeat beat: Double, value: Double) {
        guard let base = dragBase, let original = base.first(where: { $0.id == id }) else { return }
        let selected = timeline.selectedPointIDs
        let earliest = base.filter { selected.contains($0.id) }.map(\.beat).min() ?? original.beat
        let deltaBeat = max(beat - original.beat, -earliest)
        let deltaValue = value - original.value
        let moved = base.map { point -> AutomationPoint in
            guard selected.contains(point.id) else { return point }
            var p = point
            p.beat = point.beat + deltaBeat
            p.value = quantize(min(max(point.value + deltaValue, range.lowerBound), range.upperBound))
            return p
        }
        guard moved.sortedByBeat != points else { return }
        onChange(moved.sortedByBeat)
    }

    /// 空いている所のドラッグで、四角に入った点を選ぶ(Shift で今の選択に足す)
    private func marqueeGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(spaceName))
            .onChanged { value in
                if marquee == nil {
                    let keeps = NSEvent.modifierFlags.contains(.shift) && timeline.pointTarget == target
                    baseSelection = keeps ? timeline.selectedPointIDs : []
                }
                let rect = CGRect(
                    x: min(value.startLocation.x, value.location.x), y: min(value.startLocation.y, value.location.y),
                    width: abs(value.location.x - value.startLocation.x), height: abs(value.location.y - value.startLocation.y)
                )
                marquee = rect
                let inside = points.filter { point in
                    rect.contains(CGPoint(x: point.beat * transport.pixelsPerBeat, y: y(for: point.value, height: height)))
                }
                timeline.selectPoints(baseSelection.union(inside.map(\.id)), in: target)
            }
            .onEnded { _ in marquee = nil }
    }

    private func replace(_ point: AutomationPoint) {
        guard let index = points.firstIndex(where: { $0.id == point.id }), points[index] != point else { return }
        var updated = points
        updated[index] = point
        onChange(updated.sortedByBeat)
    }

    private func remove(_ id: AutomationPoint.ID) {
        onChange(points.filter { $0.id != id })
    }

    // MARK: - 座標と値

    private func y(for value: Double, height: CGFloat) -> CGFloat {
        Self.y(for: value, range: range, height: height)
    }

    private static func y(for value: Double, range: ClosedRange<Double>, height: CGFloat) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        let ratio = span > 0 ? (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span : 0.5
        return inset + (1 - ratio) * max(1, height - inset * 2)
    }

    private func value(forY y: CGFloat, height: CGFloat) -> Double {
        let ratio = 1 - (y - Self.inset) / max(1, height - Self.inset * 2)
        let value = range.lowerBound + (range.upperBound - range.lowerBound) * ratio
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
