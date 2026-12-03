import SwiftUI

/// 右側の編集パネル。選んでいるシーンのレイヤー・エフェクト・仕上げ・タイミングを変える
struct InspectorPanel: View {
    @Environment(SceneStore.self) private var scenes
    @State private var tab = Tab.layers

    enum Tab: String, CaseIterable, Identifiable {
        case layers, effects, post, clip
        var id: Self { self }
        var title: String {
            switch self {
            case .layers: "Layers"
            case .effects: "Effects"
            case .post: "Finish"
            case .clip: "Clip"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if scenes.selectedClip == nil {
                ContentUnavailableView("No Scene Selected", systemImage: "rectangle.on.rectangle.slash",
                                       description: Text("Pick a preset on the left to add a scene at the playhead, or click a scene in the timeline."))
            } else {
                Picker("Tab", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(12)
                Text("Right-click any setting, or press its waveform button, to make it react to the song or the beat.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch tab {
                        case .layers: layers
                        case .effects: effects
                        case .post: post
                        case .clip: clip
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
    }

    // MARK: - 値の読み書き

    private var patch: Binding<GroundPatch> {
        Binding(
            get: { MainActor.assumeIsolated { scenes.selectedClip?.patch ?? GroundPatch() } },
            set: { newValue in MainActor.assumeIsolated { scenes.selectedPatch = newValue } }
        )
    }

    private func layerParameter(_ layerIndex: Int, _ spec: ParameterSpec) -> Binding<GroundParameter> {
        Binding(
            get: {
                let layers = patch.wrappedValue.layers
                return layers.indices.contains(layerIndex) ? layers[layerIndex].parameters.value(spec) : GroundParameter(value: spec.defaultValue)
            },
            set: { value in
                guard patch.wrappedValue.layers.indices.contains(layerIndex) else { return }
                patch.wrappedValue.layers[layerIndex].parameters[spec.key] = value
            }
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

    // MARK: - Layers

    @ViewBuilder
    private var layers: some View {
        let current = patch.wrappedValue
        ForEach(Array(current.layers.enumerated()), id: \.element.id) { index, layer in
            InspectorSection(title: "Layer \(index + 1)", systemImage: layer.generator.systemImage) {
                HStack {
                    Picker("Generator", selection: Binding(
                        get: { layer.generator },
                        set: { generator in
                            guard patch.wrappedValue.layers.indices.contains(index) else { return }
                            patch.wrappedValue.layers[index].generator = generator
                        }
                    )) {
                        ForEach(GroundGenerator.allCases) { generator in
                            Label(generator.title, systemImage: generator.systemImage).tag(generator)
                        }
                    }
                    .labelsHidden()
                    if index > 0 {
                        Button("Remove Layer", systemImage: "trash") {
                            patch.wrappedValue.layers.remove(at: index)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                ForEach(layer.generator.specs) { spec in
                    ParameterRow(title: spec.title, parameter: layerParameter(index, spec))
                }
                Divider()
                ForEach(GroundGenerator.commonSpecs) { spec in
                    ParameterRow(title: spec.title, parameter: layerParameter(index, spec))
                }
                Divider()
                colors(layerIndex: index, layer: layer)
            }
        }
        if current.layers.count < GroundPatch.maxLayers {
            Button("Add Layer", systemImage: "plus.square.on.square") {
                patch.wrappedValue.layers.append(GroundLayer(generator: .starfield, palette: .mono))
            }
            .controlSize(.small)
        } else {
            InspectorSection(title: "Layer Blend", systemImage: "square.2.layers.3d") {
                Picker("Blend", selection: patch.blendMode) {
                    ForEach(LayerBlendMode.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                ParameterRow(title: "Layer 2 Mix", parameter: patch.layerMix)
            }
        }
    }

    @ViewBuilder
    private func colors(layerIndex: Int, layer: GroundLayer) -> some View {
        Text("Colors").font(.system(size: 11, weight: .semibold))
        GradientBar(colors: layer.colors)
        Picker("Palette", selection: Binding(
            get: { layer.palette },
            set: { palette in
                guard patch.wrappedValue.layers.indices.contains(layerIndex) else { return }
                patch.wrappedValue.layers[layerIndex].palette = palette
                if let palette { patch.wrappedValue.layers[layerIndex].colors = palette.stops }
            }
        )) {
            Text("Custom").tag(GroundPalette?.none)
            ForEach(GroundPalette.allCases) { Text($0.title).tag(GroundPalette?.some($0)) }
        }
        ForEach(Array(layer.colors.enumerated()), id: \.element.id) { index, stop in
            colorRow(layerIndex: layerIndex, index: index, stop: stop, canRemove: layer.colors.count > 2)
        }
        if layer.colors.count < GroundPalette.maxColors {
            Button("Add Color", systemImage: "plus") {
                patch.wrappedValue.layers[layerIndex].colors.append(ColorStop(hex: "#FFFFFF", position: 1))
                patch.wrappedValue.layers[layerIndex].palette = nil
            }
            .controlSize(.small)
        }
    }

    private func colorRow(layerIndex: Int, index: Int, stop: ColorStop, canRemove: Bool) -> some View {
        func update(_ change: (inout ColorStop) -> Void) {
            guard patch.wrappedValue.layers.indices.contains(layerIndex),
                  let i = patch.wrappedValue.layers[layerIndex].colors.firstIndex(where: { $0.id == stop.id }) else { return }
            var layers = patch.wrappedValue.layers
            change(&layers[layerIndex].colors[i])
            layers[layerIndex].palette = nil
            patch.wrappedValue.layers = layers
        }
        return HStack(spacing: 8) {
            ColorPicker("Color \(index + 1)", selection: Binding(
                get: { Color(hexString: stop.hex) ?? .white },
                set: { color in update { $0.hex = color.hexString } }
            ), supportsOpacity: false)
            .labelsHidden()
            Slider(value: Binding(
                get: { stop.position },
                set: { position in update { $0.position = position } }
            ), in: 0...1)
            .controlSize(.small)
            Text("\(Int((stop.position * 100).rounded()))%")
                .monospacedDigit()
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
            Button {
                guard patch.wrappedValue.layers.indices.contains(layerIndex) else { return }
                patch.wrappedValue.layers[layerIndex].colors.removeAll { $0.id == stop.id }
                patch.wrappedValue.layers[layerIndex].palette = nil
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
            Text("Add Glass, Kaleidoscope, Mirror and more on top of the layers. Effects apply from top to bottom.")
                .font(.system(size: 11))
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

    // MARK: - 仕上げ

    @ViewBuilder
    private var post: some View {
        ForEach(PostSpecs.groups) { group in
            InspectorSection(title: group.title) {
                ForEach(group.specs) { spec in
                    ParameterRow(title: spec.title, parameter: postParameter(spec))
                }
            }
        }
        Text("Glow adds bloom around bright areas. Trails keep fading copies of earlier frames. Flash set to react to Beat gives a strobe on every beat.")
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - タイミング

    @ViewBuilder
    private var clip: some View {
        if let id = scenes.selectedClipID {
            let clip = Binding(
                get: { MainActor.assumeIsolated { scenes.clip(id) ?? SceneClip(name: "", startBeat: 0, lengthBeats: 4, patch: GroundPatch()) } },
                set: { newValue in MainActor.assumeIsolated { scenes.updateClip(id) { $0 = newValue }; scenes.sortClips() } }
            )
            InspectorSection(title: "Scene") {
                TextField("Name", text: clip.name)
            }
            InspectorSection(title: "Timing (beats)") {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("Start").foregroundStyle(.secondary)
                        TextField("Start", value: clip.startBeat, format: .number.precision(.fractionLength(0...2))).labelsHidden()
                        Text("Length").foregroundStyle(.secondary)
                        TextField("Length", value: clip.lengthBeats, format: .number.precision(.fractionLength(0...2))).labelsHidden()
                    }
                    GridRow {
                        Text("Fade In").foregroundStyle(.secondary)
                        TextField("Fade In", value: clip.fadeInBeats, format: .number.precision(.fractionLength(0...2))).labelsHidden()
                        Text("Fade Out").foregroundStyle(.secondary)
                        TextField("Fade Out", value: clip.fadeOutBeats, format: .number.precision(.fractionLength(0...2))).labelsHidden()
                    }
                }
                .font(.system(size: 11))
                Text("Fade In crossfades from the previous scene. Fade Out fades to black when no scene follows right after.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Duplicate", systemImage: "plus.square.on.square") { scenes.duplicateClip(id) }
                Spacer()
                Button("Delete Scene", systemImage: "trash", role: .destructive) { scenes.deleteClip(id) }
            }
            .controlSize(.small)
        }
    }
}
