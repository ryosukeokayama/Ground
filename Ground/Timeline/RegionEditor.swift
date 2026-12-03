import SwiftUI

/// リージョンをダブルクリックしたときに開く編集画面(Tidy TL と同じ開き方)
struct RegionEditor: View {
    let regionID: Region.ID
    let kind: LaneKind

    var body: some View {
        switch kind {
        case .visual: VisualRegionEditor(regionID: regionID)
        case .effect: EffectRegionEditor(regionID: regionID)
        case .text: TextRegionEditor(regionID: regionID)
        }
    }
}

/// 編集画面の下の Timing(Tidy TL の映像リージョンと同じ)
struct RegionTimingSection: View {
    let regionID: Region.ID
    @Environment(TimelineStore.self) private var timeline

    var body: some View {
        let region = timeline.regionBinding(regionID)
        InspectorSection(title: "Timing (beats)") {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Start").foregroundStyle(.secondary)
                    TextField("Start", value: region.startBeat, format: .number.precision(.fractionLength(0...4))).labelsHidden()
                    Text("Length").foregroundStyle(.secondary)
                    TextField("Length", value: region.editableLength, format: .number.precision(.fractionLength(0...4))).labelsHidden()
                }
                GridRow {
                    Text("Fade In").foregroundStyle(.secondary)
                    TextField("Fade In", value: region.editableFadeIn, format: .number.precision(.fractionLength(0...4))).labelsHidden()
                    Text("Fade Out").foregroundStyle(.secondary)
                    TextField("Fade Out", value: region.editableFadeOut, format: .number.precision(.fractionLength(0...4))).labelsHidden()
                }
            }
            Button("Delete Region", role: .destructive) { timeline.deleteRegion(regionID) }
                .controlSize(.small)
        }
    }
}

/// 映像トラックのリージョンの編集画面。Tidy TL と同じく、まず Controls で模様と色(グラデーション)を決め、
/// Effects タブの Add Effect でエフェクトを重ねていく。Finish は画面全体の仕上げ(Ground で追加)
struct VisualRegionEditor: View {
    let regionID: Region.ID
    @Environment(TimelineStore.self) private var timeline
    @State private var tab = Tab.controls
    /// 編集しているレイヤー(0 か 1)
    @State private var layerIndex = 0

    enum Tab: String, CaseIterable, Identifiable {
        case controls, effects, finish
        var id: Self { self }
        var title: String {
            switch self {
            case .controls: "Controls"
            case .effects: "Effects"
            case .finish: "Finish"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker("Tab", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                presetMenu
            }
            .padding(12)
            Text("Right-click any setting, or press its waveform button, to make it audio reactive.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .controls: controls
                    case .effects: effects
                    case .finish: finish
                    }
                    RegionTimingSection(regionID: regionID)
                }
                .padding(12)
            }
        }
        .frame(width: 380, height: 600)
    }

    // MARK: - 値の読み書き

    private var patch: Binding<GroundPatch> {
        Binding(
            get: { MainActor.assumeIsolated { timeline.region(regionID)?.visualPatch ?? GroundPatch() } },
            set: { newValue in MainActor.assumeIsolated { timeline.updateRegion(regionID) { $0.visualPatch = newValue } } }
        )
    }

    private var layer: Binding<GroundLayer> {
        Binding(
            get: {
                let layers = patch.wrappedValue.layers
                return layers.indices.contains(layerIndex) ? layers[layerIndex] : layers[0]
            },
            set: { newValue in
                guard patch.wrappedValue.layers.indices.contains(layerIndex) else { return }
                patch.wrappedValue.layers[layerIndex] = newValue
            }
        )
    }

    private func layerParameter(_ spec: ParameterSpec) -> Binding<GroundParameter> {
        Binding(
            get: { layer.wrappedValue.parameters.value(spec) },
            set: { layer.wrappedValue.parameters[spec.key] = $0 }
        )
    }

    private func effectParameter(_ effectID: GroundEffect.ID, _ spec: ParameterSpec) -> Binding<GroundParameter> {
        Binding(
            get: { patch.wrappedValue.effects.first { $0.id == effectID }?.parameters.value(spec) ?? GroundParameter(value: spec.defaultValue) },
            set: { value in
                guard let index = patch.wrappedValue.effects.firstIndex(where: { $0.id == effectID }) else { return }
                patch.wrappedValue.effects[index].parameters[spec.key] = value
            }
        )
    }

    private func postParameter(_ spec: ParameterSpec) -> Binding<GroundParameter> {
        Binding(
            get: { patch.wrappedValue.post.value(spec) },
            set: { patch.wrappedValue.post[spec.key] = $0 }
        )
    }

    // MARK: - プリセット

    /// 最初から入っている組み合わせを、このリージョンに読み込む
    private var presetMenu: some View {
        Menu {
            ForEach(ScenePreset.Category.allCases) { category in
                Section(category.rawValue) {
                    ForEach(ScenePreset.all.filter { $0.category == category }) { preset in
                        Button(preset.name) {
                            patch.wrappedValue = preset.patch
                            layerIndex = 0
                        }
                    }
                }
            }
        } label: {
            Label("Presets", systemImage: "square.grid.2x2")
        }
        .fixedSize()
        .help("Load a ready-made look into this region, then adjust it")
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        let current = patch.wrappedValue
        InspectorSection(title: "Background") {
            Picker("Background", selection: patch.isColorless) {
                Text("Gradient").tag(false)
                Text("No Color").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if current.isColorless {
                Text("Nothing is drawn: the picture stays black, so only lyrics and effects show.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if !current.isColorless {
            generatorControls
        }
    }

    @ViewBuilder
    private var generatorControls: some View {
        let current = patch.wrappedValue
        if current.layers.count > 1 {
            Picker("Layer", selection: $layerIndex) {
                Text("Layer 1").tag(0)
                Text("Layer 2").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        let editing = layer.wrappedValue
        InspectorSection(title: "Generator") {
            Picker("Generator", selection: layer.generator) {
                ForEach(GroundGenerator.allCases) { generator in
                    Label(generator.title, systemImage: generator.systemImage).tag(generator)
                }
            }
            .labelsHidden()
            ForEach(editing.generator.specs) { spec in
                ParameterRow(title: spec.title, parameter: layerParameter(spec))
            }
        }
        InspectorSection(title: "Colors") {
            GradientBar(colors: editing.colors, height: 16)
            Picker("Palette", selection: Binding(
                get: { layer.wrappedValue.palette },
                set: { palette in
                    layer.wrappedValue.palette = palette
                    if let palette { layer.wrappedValue.colors = palette.stops }
                }
            )) {
                Text("Custom").tag(GroundPalette?.none)
                ForEach(GroundPalette.allCases) { Text($0.title).tag(GroundPalette?.some($0)) }
            }
            ForEach(Array(editing.colors.enumerated()), id: \.element.id) { index, stop in
                colorRow(index: index, stop: stop, canRemove: editing.colors.count > 2)
            }
            if editing.colors.count < GroundPalette.maxColors {
                Button("Add Color", systemImage: "plus") {
                    layer.wrappedValue.colors.append(ColorStop(hex: "#FFFFFF", position: 1))
                    layer.wrappedValue.palette = nil
                }
                .controlSize(.small)
            }
            ForEach(GroundGenerator.commonSpecs) { spec in
                ParameterRow(title: spec.title, parameter: layerParameter(spec))
            }
        }
        InspectorSection(title: "Second Layer") {
            if current.layers.count > 1 {
                Picker("Blend", selection: patch.blendMode) {
                    ForEach(LayerBlendMode.allCases) { Text($0.title).tag($0) }
                }
                ParameterRow(title: "Amount", parameter: patch.layerMix)
                Button("Remove Layer 2", systemImage: "minus", role: .destructive) {
                    patch.wrappedValue.layers = Array(patch.wrappedValue.layers.prefix(1))
                    layerIndex = 0
                }
                .controlSize(.small)
            } else {
                Text("Stack a second generator on top and blend the two.")
                    .foregroundStyle(.secondary)
                Button("Add Layer 2", systemImage: "plus") {
                    patch.wrappedValue.layers.append(GroundLayer(generator: .starfield, palette: .ice))
                    layerIndex = 1
                }
                .controlSize(.small)
            }
        }
    }

    private func colorRow(index: Int, stop: ColorStop, canRemove: Bool) -> some View {
        HStack(spacing: 8) {
            ColorSwatchButton(hex: Binding(
                get: { stop.hex },
                set: { hex in
                    guard let i = layer.wrappedValue.colors.firstIndex(where: { $0.id == stop.id }) else { return }
                    layer.wrappedValue.colors[i].hex = hex
                    layer.wrappedValue.palette = nil
                }
            ), title: "Color \(index + 1)")
            Text("Color \(index + 1)")
                .frame(width: 52, alignment: .leading)
            Slider(value: Binding(
                get: { stop.position },
                set: { position in
                    guard let i = layer.wrappedValue.colors.firstIndex(where: { $0.id == stop.id }) else { return }
                    layer.wrappedValue.colors[i].position = position
                    layer.wrappedValue.palette = nil
                }
            ), in: 0...1)
            .controlSize(.small)
            Text("\(Int((stop.position * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
            Button {
                layer.wrappedValue.colors.removeAll { $0.id == stop.id }
                layer.wrappedValue.palette = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .disabled(!canRemove)
        }
    }

    // MARK: - Effects

    @ViewBuilder
    private var effects: some View {
        let current = patch.wrappedValue
        if current.effects.isEmpty {
            Text("Add Glass, Kaleidoscope, Distortion and more on top of the generator to build the look.")
                .foregroundStyle(.secondary)
        }
        ForEach(Array(current.effects.enumerated()), id: \.element.id) { index, effect in
            InspectorSection(title: effect.kind.title, systemImage: effect.kind.systemImage) {
                HStack(spacing: 6) {
                    Toggle("On", isOn: Binding(
                        get: { effect.isEnabled },
                        set: { isOn in
                            guard let i = patch.wrappedValue.effects.firstIndex(where: { $0.id == effect.id }) else { return }
                            patch.wrappedValue.effects[i].isEnabled = isOn
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer()
                    Button("Move Up", systemImage: "chevron.up") { moveEffect(effect.id, by: -1) }
                        .disabled(index == 0)
                    Button("Move Down", systemImage: "chevron.down") { moveEffect(effect.id, by: 1) }
                        .disabled(index == current.effects.count - 1)
                    Button("Remove", systemImage: "trash") { patch.wrappedValue.effects.removeAll { $0.id == effect.id } }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                ForEach(effect.kind.specs) { spec in
                    ParameterRow(title: spec.title, parameter: effectParameter(effect.id, spec))
                }
            }
        }
        Menu("Add Effect") {
            ForEach(GroundEffectKind.allCases) { kind in
                Button(kind.title, systemImage: kind.systemImage) {
                    patch.wrappedValue.effects.append(GroundEffect(kind: kind))
                }
            }
        }
        .fixedSize()
        .disabled(current.effects.count >= GroundPatch.maxEffects)
    }

    private func moveEffect(_ id: GroundEffect.ID, by offset: Int) {
        var effects = patch.wrappedValue.effects
        guard let index = effects.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard effects.indices.contains(target) else { return }
        effects.swapAt(index, target)
        patch.wrappedValue.effects = effects
    }

    // MARK: - Finish

    @ViewBuilder
    private var finish: some View {
        Text("Applied to the whole picture while this region is showing. When regions overlap, these blend by how much of each is visible.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(PostSpecs.groups) { group in
            InspectorSection(title: group.title) {
                ForEach(group.specs) { spec in
                    ParameterRow(title: spec.title, parameter: postParameter(spec))
                }
            }
        }
    }
}
