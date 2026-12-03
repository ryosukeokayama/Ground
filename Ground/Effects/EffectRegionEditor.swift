import SwiftUI

/// エフェクトトラックのリージョンの編集画面。エフェクトの種類を選び、その設定を決める
struct EffectRegionEditor: View {
    let regionID: Region.ID
    @Environment(TimelineStore.self) private var timeline

    var body: some View {
        let current = effect.wrappedValue
        VStack(alignment: .leading, spacing: 0) {
            Picker("Effect", selection: effect.kind) {
                ForEach(ScreenEffectKind.allCases) { kind in
                    Label(kind.title, systemImage: kind.systemImage).tag(kind)
                }
            }
            .labelsHidden()
            .padding(12)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    InspectorSection(title: current.kind.title, systemImage: current.kind.systemImage) {
                        Text(help(for: current.kind))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ParameterRow(title: "Amount", parameter: effect.amount)
                        switch current.kind {
                        case .flash:
                            flashFields
                        case .segmentFlash:
                            segmentFields(current)
                            flashFields
                        case .hueInvert:
                            Picker("React To", selection: effect.source) {
                                ForEach(AudioBand.allCases.filter { $0 != .off }) { Text($0.title).tag($0) }
                            }
                            slider("Threshold", value: effect.threshold)
                        case .glass:
                            Picker("Pattern", selection: effect.glassPattern) {
                                ForEach(GlassPattern.allCases) { Text($0.title).tag($0) }
                            }
                            slider("Size", value: effect.scale)
                            slider("Motion", value: effect.speed)
                        case .distort:
                            Picker("Direction", selection: effect.distortDirection) {
                                ForEach(DistortDirection.allCases) { Text($0.title).tag($0) }
                            }
                            slider("Scale", value: effect.scale)
                            slider("Speed", value: effect.speed)
                        case .noise:
                            Picker("Style", selection: effect.noiseStyle) {
                                ForEach(NoiseStyle.allCases) { Text($0.title).tag($0) }
                            }
                            slider("Size", value: effect.scale)
                            slider("Speed", value: effect.speed)
                        }
                    }
                    RegionTimingSection(regionID: regionID)
                }
                .padding(12)
            }
        }
        .frame(width: 380, height: 520)
    }

    private var effect: Binding<ScreenEffect> {
        Binding(
            get: { MainActor.assumeIsolated { timeline.region(regionID)?.screenEffect ?? ScreenEffect() } },
            set: { newValue in MainActor.assumeIsolated { timeline.updateRegion(regionID) { $0.screenEffect = newValue } } }
        )
    }

    @ViewBuilder
    private var flashFields: some View {
        Picker("Rate", selection: effect.rate) {
            ForEach(FlashRate.choices) { Text($0.title).tag($0) }
        }
        Picker("Speed Up To", selection: effect.endRate) {
            Text("Keep Rate").tag(FlashRate?.none)
            ForEach(FlashRate.choices) { Text($0.title).tag(FlashRate?.some($0)) }
        }
        .help("For build-ups: the rate steps up toward this one by the end of the region")
        Picker("Color", selection: effect.flashMode) {
            ForEach(FlashMode.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        slider("Fade", value: effect.fade)
            .help("0% switches on and off sharply. Raise it to let each flash fade out over that share of the beat interval.")
    }

    @ViewBuilder
    private func segmentFields(_ current: ScreenEffect) -> some View {
        Picker("Split", selection: effect.segments) {
            ForEach(SegmentLayout.allCases) { Text($0.title).tag($0) }
        }
        Picker("Apply To", selection: effect.segmentInverted) {
            Text("This Part").tag(false)
            Text("Everything Else").tag(true)
        }
        .pickerStyle(.segmented)
        .help("Everything Else inverts the split: with Blackout, only the chosen part stays lit")
        Picker("Order", selection: effect.segmentOrder) {
            ForEach(SegmentOrder.allCases) { Text($0.title).tag($0) }
        }
        if current.segmentOrder == .fixed {
            Picker("Area", selection: effect.segmentIndex) {
                ForEach(0..<current.segments.count, id: \.self) { index in
                    Text(current.segments.segmentTitle(index)).tag(index)
                }
            }
        }
        SegmentPreview(layout: current.segments, highlighted: current.segmentOrder == .fixed ? current.segmentIndex : nil,
                       isInverted: current.segmentInverted)
            .frame(height: 54)
    }

    private func slider(_ title: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 84, alignment: .leading)
            Slider(value: value, in: 0...1)
                .controlSize(.small)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        .font(.system(size: 11))
    }

    private func help(for kind: ScreenEffectKind) -> String {
        switch kind {
        case .flash: "Flashes the whole picture white or black in time with the beat."
        case .segmentFlash: "Splits the screen and flashes one part at a time, fixed or chasing across. Choose Everything Else to invert it: with Blackout, only that part stays lit."
        case .hueInvert: "Flips the colors to the opposite hue when the chosen sound gets louder than the threshold."
        case .glass: "Looks through ribbed or patterned glass."
        case .distort: "Bends the picture with waves, ripples or a swirl."
        case .noise: "Adds film grain, TV static, glitches or VHS lines."
        }
    }
}

/// 分け方の見本(16:9 の枠)
private struct SegmentPreview: View {
    let layout: SegmentLayout
    let highlighted: Int?
    var isInverted = false

    var body: some View {
        Canvas { context, size in
            let frame = CGRect(x: (size.width - size.height * 16 / 9) / 2, y: 0, width: size.height * 16 / 9, height: size.height)
            context.fill(Path(frame), with: .color(.black.opacity(0.4)))
            for index in 0..<layout.count {
                let r = layout.rect(index)
                let cell = CGRect(x: frame.minX + r.x * frame.width, y: r.y * frame.height,
                                  width: r.width * frame.width, height: r.height * frame.height).insetBy(dx: 1, dy: 1)
                // 反転のときは選んだ場所以外を色付けする
                let isAffected = highlighted.map { (index == $0) != isInverted } ?? false
                context.fill(Path(cell), with: .color(isAffected ? Theme.accent : Color.white.opacity(0.08)))
                context.draw(Text("\(index + 1)").font(.system(size: 9)).foregroundStyle(Theme.secondaryText),
                             at: CGPoint(x: cell.midX, y: cell.midY))
            }
        }
    }
}
