import AppKit
import SwiftUI

/// タイムラインウインドウのキーボード・トラックパッド操作
/// - ⌘ + スクロール: 縦スクロールは縦ズーム、横スクロールは横ズーム。1 回の操作の間は最初に動かした方向だけを受け付ける
/// - ピンチ: 横ズーム(⌘ 不要)
/// - Return: 再生ヘッドを先頭に戻す(文字入力中は入力欄に渡す)
/// - C: サイクルのオン・オフ
/// - ⌘C / ⌘X / ⌘V / ⌘D / ⌘A: リージョンのコピー・カット・再生ヘッド位置へペースト・複製・全選択
/// - ⌘Z / ⇧⌘Z: 取り消し・やり直し(文字入力中は入力欄の取り消し)
struct TimelineInputMonitor: NSViewRepresentable {
    var transport: TransportState
    var timeline: TimelineStore
    /// ズームの要求。カーソル位置を中心にスクロール位置を合わせるのは受け取った側で行う
    var onZoom: (TimelineZoom) -> Void
    var project: ProjectStore

    func makeCoordinator() -> Coordinator {
        Coordinator(transport: transport, timeline: timeline)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.transport = transport
        context.coordinator.timeline = timeline
        context.coordinator.onZoom = onZoom
        context.coordinator.project = project
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator {
        var transport: TransportState
        var timeline: TimelineStore
        var onZoom: ((TimelineZoom) -> Void)?
        var project: ProjectStore?
        weak var view: NSView?

        private enum ZoomAxis {
            case horizontal
            case vertical
        }

        private var monitor: Any?
        private var lockedAxis: ZoomAxis?
        private var lastEventTime: TimeInterval = 0

        /// ホイール付きマウス(フェーズ情報がない)では、この時間スクロールが止まったら 1 回の操作の終わりとみなす
        private static let wheelGestureGap: TimeInterval = 0.3

        init(transport: TransportState, timeline: TimelineStore) {
            self.transport = transport
            self.timeline = timeline
        }

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .keyDown]) { [weak self] event in
                guard let self else { return event }
                let consumed = MainActor.assumeIsolated { self.handle(event) }
                return consumed ? nil : event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// 処理したら true(他のビューには渡さない)
        private func handle(_ event: NSEvent) -> Bool {
            switch event.type {
            case .scrollWheel: handleScrollZoom(event)
            case .magnify: handleMagnify(event)
            case .keyDown: handleReturnKey(event) || handleEditKey(event)
            default: false
            }
        }

        private func isInsideTimeline(_ event: NSEvent) -> Bool {
            guard let view, let window = view.window, event.window === window else { return false }
            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }

        private func handleMagnify(_ event: NSEvent) -> Bool {
            guard isInsideTimeline(event) else { return false }
            onZoom?(TimelineZoom(axis: .horizontal, factor: 1 + event.magnification, anchor: anchor(of: event)))
            return true
        }

        /// カーソルの位置(このビューの左上を原点とする)
        private func anchor(of event: NSEvent) -> CGPoint {
            guard let view else { return .zero }
            let point = view.convert(event.locationInWindow, from: nil)
            return CGPoint(x: point.x, y: view.isFlipped ? point.y : view.bounds.height - point.y)
        }

        private func handleReturnKey(_ event: NSEvent) -> Bool {
            let returnKeys: Set<UInt16> = [36, 76]  // Return、テンキーの Enter
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.capsLock, .numericPad, .function])
            guard returnKeys.contains(event.keyCode), modifiers.isEmpty,
                  let window = view?.window, event.window === window else { return false }
            // 文字を入力中(入力欄にカーソルがある)なら入力欄に任せる
            if window.firstResponder is NSText { return false }
            transport.returnToStart()
            return true
        }

        /// サイクルの切り替えとリージョンの編集のショートカット。文字入力中は入力欄に任せる
        private func handleEditKey(_ event: NSEvent) -> Bool {
            guard let window = view?.window, event.window === window,
                  !(window.firstResponder is NSText),
                  let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.capsLock, .numericPad, .function])

            // Delete / 前方削除: 選んだオートメーションの点かリージョン
            if modifiers.isEmpty, event.keyCode == 51 || event.keyCode == 117 {
                return timeline.deleteSelection(transport: transport)
            }
            if modifiers.isEmpty, key == "c" {
                transport.isCycleEnabled.toggle()
                return true
            }
            if key == "z", modifiers == .command || modifiers == [.command, .shift] {
                if modifiers.contains(.shift) { project?.redo() } else { project?.undo() }
                return true
            }
            guard modifiers == .command else { return false }
            switch key {
            case "c": timeline.copy(transport: transport)
            case "x": timeline.cut(transport: transport)
            case "v": timeline.paste(transport: transport)
            case "d": timeline.duplicateSelection()
            case "a": timeline.selectAll()
            default: return false
            }
            return true
        }

        private func handleScrollZoom(_ event: NSEvent) -> Bool {
            guard isInsideTimeline(event) else { return false }

            let isTrackpadGesture = event.phase != [] || event.momentumPhase != []
            let gestureStarted = event.phase.contains(.began)
                || (!isTrackpadGesture && event.timestamp - lastEventTime > Self.wheelGestureGap)
            lastEventTime = event.timestamp

            guard event.modifierFlags.contains(.command) else {
                lockedAxis = nil
                return false
            }

            // 慣性スクロールではズームしない(ズームの続きとして扱い、終わったらロックを外す)
            if event.momentumPhase != [] {
                if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) { lockedAxis = nil }
                return true
            }

            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            if gestureStarted || lockedAxis == nil {
                guard dx != 0 || dy != 0 else { return true }
                lockedAxis = abs(dx) > abs(dy) ? .horizontal : .vertical
            }

            let scale: Double = event.hasPreciseScrollingDeltas ? 0.01 : 0.1
            switch lockedAxis {
            case .horizontal:
                onZoom?(TimelineZoom(axis: .horizontal, factor: exp(dx * scale), anchor: anchor(of: event)))
            case .vertical:
                onZoom?(TimelineZoom(axis: .vertical, factor: exp(dy * scale), anchor: anchor(of: event)))
            case nil:
                break
            }

            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                lockedAxis = nil
            }
            return true
        }
    }
}

/// ⌘ + スクロール・ピンチによるズーム
struct TimelineZoom {
    enum Axis {
        case horizontal
        case vertical
    }

    var axis: Axis
    var factor: Double
    /// カーソルの位置(タイムラインの右側の領域の左上が原点)
    var anchor: CGPoint
}
