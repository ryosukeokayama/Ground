import AppKit
import SwiftUI

/// 下側のタイムライン。小節の目盛り・曲の波形・シーンを並べる。
/// シーンはドラッグで動かし(1 拍単位)、右端をドラッグで長さを変える。目盛りをクリック・ドラッグで再生位置を動かす
struct TimelinePanel: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(AudioTrack.self) private var audio
    @Environment(Transport.self) private var transport
    @State private var pixelsPerBeat: Double = 10
    @State private var dragOrigin: [SceneClip.ID: (start: Double, length: Double)] = [:]

    private let rulerHeight: CGFloat = 20
    private let clipHeight: CGFloat = 54
    private let waveformHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView(.horizontal) {
                let total = scenes.totalBeats(songDuration: audio.duration)
                let width = max(CGFloat(total * pixelsPerBeat), 100)
                ZStack(alignment: .topLeading) {
                    grid(totalBeats: total, width: width)
                    ruler(width: width)
                    ForEach(scenes.clips) { clip in
                        clipBlock(clip)
                    }
                    PlayheadLine(pixelsPerBeat: pixelsPerBeat)
                        .allowsHitTesting(false)
                }
                .frame(width: width, height: rulerHeight + clipHeight + waveformHeight + 12, alignment: .topLeading)
            }
            .background(Theme.lane)
        }
        .background(Theme.chrome)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Timeline").font(.system(size: 11, weight: .semibold))
            if let name = audio.fileName {
                Label(name, systemImage: audio.url == nil ? "exclamationmark.triangle" : "music.note")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Button("Import Song…", systemImage: "music.note") { audio.chooseFile() }
                    .controlSize(.small)
            }
            if audio.isLoading { ProgressView().controlSize(.mini) }
            Spacer()
            Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
            Slider(value: $pixelsPerBeat, in: 2...60)
                .frame(width: 120)
                .controlSize(.mini)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .frame(height: 28)
    }

    // MARK: - 目盛りと波形

    private func grid(totalBeats: Double, width: CGFloat) -> some View {
        let px = pixelsPerBeat
        let beatsPerBar = max(scenes.beatsPerBar, 1)
        let peaks = audio.peaks
        let peaksPerSecond = audio.peaksPerSecond
        let store = scenes
        let waveTop = rulerHeight + clipHeight + 8
        let waveHeight = waveformHeight
        return Canvas { context, size in
            // 拍と小節の線
            let beatCount = Int(totalBeats.rounded(.up))
            for beat in 0...max(beatCount, 0) {
                let x = CGFloat(Double(beat) * px)
                let isBar = beat % beatsPerBar == 0
                if !isBar && px < 6 { continue }
                var path = Path()
                path.move(to: CGPoint(x: x, y: rulerHeight))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(isBar ? Theme.barLine : Theme.beatLine), lineWidth: 1)
            }
            // 波形(1 ピクセルごとに、その幅の中のいちばん大きい音)
            guard !peaks.isEmpty else { return }
            let mid = waveTop + waveHeight / 2
            var path = Path()
            var x: CGFloat = 0
            while x < size.width {
                let startSeconds = store.seconds(atBeat: Double(x) / px)
                let endSeconds = store.seconds(atBeat: Double(x + 1) / px)
                let from = max(0, Int(startSeconds * peaksPerSecond))
                let to = min(peaks.count, max(from + 1, Int(endSeconds * peaksPerSecond)))
                if from < to {
                    let peak = CGFloat(peaks[from..<to].max() ?? 0)
                    path.move(to: CGPoint(x: x, y: mid - peak * waveHeight / 2))
                    path.addLine(to: CGPoint(x: x, y: mid + peak * waveHeight / 2))
                }
                x += 1
            }
            context.stroke(path, with: .color(Theme.waveform.opacity(0.7)), lineWidth: 1)
        }
        .frame(width: width)
    }

    private func ruler(width: CGFloat) -> some View {
        let px = pixelsPerBeat
        let beatsPerBar = max(scenes.beatsPerBar, 1)
        let step = px * Double(beatsPerBar) < 28 ? 4 : 1
        let barCount = Int((Double(width) / px / Double(beatsPerBar)).rounded(.up))
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Theme.chrome)
            ForEach(Array(stride(from: 0, through: barCount, by: step)), id: \.self) { bar in
                Text("\(bar + 1)")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .offset(x: CGFloat(Double(bar * beatsPerBar) * px) + 3, y: 4)
            }
        }
        .frame(width: width, height: rulerHeight)
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            seek(toX: value.location.x)
        })
    }

    private func seek(toX x: CGFloat) {
        let beat = max(0, Double(x) / pixelsPerBeat)
        transport.seek(to: max(0, scenes.seconds(atBeat: beat)))
    }

    // MARK: - シーン

    private func clipBlock(_ clip: SceneClip) -> some View {
        let px = pixelsPerBeat
        let isSelected = clip.id == scenes.selectedClipID
        let width = max(CGFloat(clip.lengthBeats * px), 6)
        let colors = clip.patch.layers.first?.colors ?? []
        return ZStack(alignment: .topLeading) {
            GradientBar(colors: colors, height: clipHeight)
                .opacity(0.85)
            // フェードの三角
            if clip.fadeInBeats > 0 {
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: CGFloat(clip.fadeInBeats * px), y: 0))
                    path.addLine(to: CGPoint(x: 0, y: clipHeight))
                    path.closeSubpath()
                }
                .fill(.black.opacity(0.35))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.name)
                    .font(.system(size: 11, weight: .semibold))
                Text(clip.patch.label)
                    .font(.system(size: 9))
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.8), radius: 2)
            .lineLimit(1)
            .padding(6)
            // 長さを変える取っ手
            Rectangle()
                .fill(.white.opacity(isSelected ? 0.5 : 0.001))
                .frame(width: 6, height: clipHeight)
                .offset(x: width - 6)
                .gesture(DragGesture(minimumDistance: 1)
                    .onChanged { value in resize(clip, translation: value.translation.width) }
                    .onEnded { _ in dragOrigin[clip.id] = nil })
                .onHover { inside in
                    if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                }
        }
        .frame(width: width, height: clipHeight, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isSelected ? Color.white : Color.black.opacity(0.5), lineWidth: isSelected ? 2 : 1))
        .offset(x: CGFloat(clip.startBeat * px), y: rulerHeight + 4)
        .onTapGesture { scenes.selectedClipID = clip.id }
        .gesture(DragGesture(minimumDistance: 3)
            .onChanged { value in move(clip, translation: value.translation.width) }
            .onEnded { _ in
                dragOrigin[clip.id] = nil
                scenes.sortClips()
            })
        .contextMenu {
            Button("Duplicate") { scenes.duplicateClip(clip.id) }
            Button("Delete", role: .destructive) { scenes.deleteClip(clip.id) }
        }
    }

    private func origin(of clip: SceneClip) -> (start: Double, length: Double) {
        if let origin = dragOrigin[clip.id] { return origin }
        let origin = (clip.startBeat, clip.lengthBeats)
        dragOrigin[clip.id] = origin
        scenes.selectedClipID = clip.id
        return origin
    }

    private func move(_ clip: SceneClip, translation: CGFloat) {
        let origin = origin(of: clip)
        let start = max(0, (origin.start + Double(translation) / pixelsPerBeat).rounded())
        guard start != clip.startBeat else { return }
        scenes.updateClip(clip.id) { $0.startBeat = start }
    }

    private func resize(_ clip: SceneClip, translation: CGFloat) {
        let origin = origin(of: clip)
        let length = max(1, (origin.length + Double(translation) / pixelsPerBeat).rounded())
        guard length != clip.lengthBeats else { return }
        scenes.updateClip(clip.id) { $0.lengthBeats = length }
    }
}

/// 再生位置の線(ここだけが毎コマ描き直される)
struct PlayheadLine: View {
    let pixelsPerBeat: Double
    @Environment(SceneStore.self) private var scenes
    @Environment(Transport.self) private var transport

    var body: some View {
        let x = CGFloat(max(0, scenes.beat(atSeconds: transport.seconds)) * pixelsPerBeat)
        Rectangle()
            .fill(Theme.playhead)
            .frame(width: 1.5)
            .frame(maxHeight: .infinity)
            .offset(x: x)
    }
}
