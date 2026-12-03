import AppKit
import SwiftUI

/// 左側のプリセット一覧。クリックで再生位置にシーンとして足す(Option クリックで選んでいるシーンを置き換える)
struct PresetBrowser: View {
    @Environment(SceneStore.self) private var scenes
    @Environment(Transport.self) private var transport
    @State private var category: ScenePreset.Category?
    private let thumbnails = PresetThumbnails.shared

    private var presets: [ScenePreset] {
        ScenePreset.all.filter { category == nil || $0.category == category }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Presets")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.top, 12)
            Picker("Category", selection: $category) {
                Text("All").tag(ScenePreset.Category?.none)
                ForEach(ScenePreset.Category.allCases) { Text($0.rawValue).tag(ScenePreset.Category?.some($0)) }
            }
            .labelsHidden()
            .padding(.horizontal, 12)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 10) {
                    ForEach(presets) { preset in
                        card(preset)
                    }
                }
                .padding(12)
            }
            Text("Click to add at the playhead. ⌥-click to replace the selected scene.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
        }
        .background(Theme.panel)
    }

    private func card(_ preset: ScenePreset) -> some View {
        Button {
            if NSEvent.modifierFlags.contains(.option), let id = scenes.selectedClipID {
                scenes.applyPreset(preset, to: id)
            } else {
                scenes.addClip(preset: preset, atBeat: max(0, scenes.beat(atSeconds: transport.seconds)))
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    Rectangle().fill(.black)
                    if let image = thumbnails.image(for: preset) {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                Text(preset.name)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(Theme.text)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(preset.patch.label)
        .task { thumbnails.prepare(preset) }
        .contextMenu {
            Button("Add at Playhead") {
                scenes.addClip(preset: preset, atBeat: max(0, scenes.beat(atSeconds: transport.seconds)))
            }
            Button("Replace Selected Scene") {
                if let id = scenes.selectedClipID { scenes.applyPreset(preset, to: id) }
            }
            .disabled(scenes.selectedClipID == nil)
        }
    }
}
