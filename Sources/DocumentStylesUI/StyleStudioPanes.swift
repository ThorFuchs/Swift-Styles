#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import Paint
import SwiftUI

// MARK: - Color

/// Every color token with its light and dark value. A token shared by both modes has one editor
/// and says so; an alias names the token to edit instead. Contrast is shown against the page.
struct ColorStudioPane: View {
    let model: StyleStudioModel

    var body: some View {
        let colors = model.tokens.colors
        if colors.isEmpty {
            ContentUnavailableView("No Colors", systemImage: "paintpalette",
                                   description: Text("This style defines no color tokens."))
        } else {
            Form {
                Section {
                    ForEach(colors) { token in
                        ColorTokenRow(model: model, token: token)
                    }
                } header: {
                    Text("Colors")
                } footer: {
                    Text("Contrast is measured against the page color of the same mode. Text needs 4.5:1.")
                }
            }
            .formStyle(.grouped)
        }
    }
}

private struct ColorTokenRow: View {
    let model: StyleStudioModel
    let token: StudioToken

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(token.id).font(.body.monospaced())
                if token.isShared {
                    Text("Light and dark").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let summary = token.summary {
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                ForEach(token.isShared ? [ThemeMode.light] : ThemeMode.allCases, id: \.self) { mode in
                    ColorSlotEditor(model: model, token: token, mode: mode)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(token.id)
    }
}

/// One mode of a color token: picker, hex and the contrast with the page.
struct ColorSlotEditor: View {
    let model: StyleStudioModel
    let token: StudioToken
    let mode: ThemeMode
    /// The contrast with the page that the color needs, or `nil` to show none.
    var minimumContrast: Double? = 4.5
    @State private var text = ""

    private var hex: String { model.hex(token.path, mode) ?? "#000000" }
    private var modeName: String { token.isShared ? "Light and dark" : (mode == .light ? "Light" : "Dark") }

    var body: some View {
        let alias = token.slots[mode]?.alias
        VStack(alignment: .leading, spacing: 4) {
            Text(modeName).font(.caption.weight(.semibold))
            HStack(spacing: 6) {
                ColorPicker(modeName, selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .disabled(alias != nil)
                    .accessibilityLabel("\(token.id), \(modeName)")
                    .accessibilityValue(hex)
                if let alias {
                    Text("→ \(alias.description)").font(.caption.monospaced())
                        .accessibilityLabel("Refers to \(alias.description)")
                } else {
                    TextField("Hex", text: $text)
                        .labelsHidden()
                        .font(.body.monospaced())
                        .frame(width: 84)
                        .onSubmit { commit(text) }
                        .accessibilityLabel("\(token.id) \(modeName) hex")
                        .accessibilityIdentifier("color.\(token.id).\(mode.rawValue).hex")
                }
            }
            if let minimumContrast, let ratio = contrast {
                ContrastLabel(ratio: ratio, minimum: minimumContrast, subject: "the page")
            }
        }
        .onAppear { text = hex }
        .onChange(of: hex) { _, value in text = value }
    }

    private var contrast: Double? {
        guard let page = model.preview.compiled?.resolved.mode(mode).paper.hex,
              page.uppercased() != hex.uppercased() else { return nil }
        return StudioColor.contrast(hex, page)
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(themeHex: hex) }, set: { commit($0.themeHex) })
    }

    private func commit(_ value: String) {
        guard value.uppercased() != hex.uppercased() else { return }
        model.edit { try $0.setColor(token.path, mode: mode, hex: value) }
        text = hex
    }
}

// MARK: - Scale

/// Sizes and spacing: dimensions with their unit, typography sizes and line heights.
struct ScaleStudioPane: View {
    let model: StyleStudioModel

    var body: some View {
        let scale = model.tokens.scale
        if scale.isEmpty {
            ContentUnavailableView("No Scale", systemImage: "ruler",
                                   description: Text("This style defines no sizes."))
        } else {
            Form {
                Section("Type") {
                    ForEach(scale.filter { $0.kind == .typography }) { token in
                        TypographyScaleRow(model: model, token: token)
                    }
                }
                Section("Spacing and Sizes") {
                    ForEach(scale.filter { $0.kind == .dimension }) { token in
                        DimensionScaleRow(model: model, token: token)
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
}

private struct DimensionScaleRow: View {
    let model: StyleStudioModel
    let token: StudioToken

    var body: some View {
        let mode = token.isShared ? ThemeMode.light : model.previewMode
        let slot = token.slots[mode]
        let value = slot?.value["value"]?.numberValue ?? 0
        let unit = slot?.value["unit"]?.stringValue ?? "px"
        LabeledContent {
            if let alias = slot?.alias {
                Text("→ \(alias.description)").font(.caption.monospaced())
            } else {
                NumberField(label: token.id, unit: unit, value: value, step: unit == "rem" || unit == "em" ? 0.125 : 1) {
                    newValue in model.edit { try $0.setDimension(token.path, mode: mode, value: newValue) }
                }
            }
        } label: {
            VStack(alignment: .leading) {
                Text(token.id).font(.body.monospaced())
                if let summary = token.summary { Text(summary).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

private struct TypographyScaleRow: View {
    let model: StyleStudioModel
    let token: StudioToken

    var body: some View {
        let mode = token.isShared ? ThemeMode.light : model.previewMode
        let slot = token.slots[mode]
        let size = slot?.value["fontSize"]?["value"]?.numberValue ?? 0
        let unit = slot?.value["fontSize"]?["unit"]?.stringValue ?? "px"
        let leading = slot?.value["lineHeight"]?.numberValue ?? 1
        VStack(alignment: .leading, spacing: 6) {
            Text(token.id).font(.body.monospaced())
            if let family = slot?.value["fontFamily"]?.stringValue {
                Text(family).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                NumberField(label: "\(token.id) size", unit: unit, value: size, step: 1) { newValue in
                    model.edit { try $0.setFontSize(token.path, mode: mode, value: newValue) }
                }
                NumberField(label: "\(token.id) line height", unit: "×", value: leading, step: 0.05) { newValue in
                    model.edit { try $0.setLineHeight(token.path, mode: mode, value: newValue) }
                }
            }
        }
    }
}

/// A number with a stepper; Return commits, a step commits at once. Fully keyboard operable.
struct NumberField: View {
    let label: String
    let unit: String
    let value: Double
    let step: Double
    var minimum: Double? = 0
    let commit: (Double) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            TextField(label, text: $text)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .frame(width: 64)
                .onSubmit { if let number = Double(text.replacingOccurrences(of: ",", with: ".")) { commit(number) } }
                .accessibilityLabel(label)
                .accessibilityValue("\(format(value)) \(unit)")
                .accessibilityIdentifier("scale.\(label)")
            Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
            Stepper(label, onIncrement: { commit(value + step) }, onDecrement: { commit(minimum.map { max($0, value - step) } ?? value - step) })
                .labelsHidden()
                .accessibilityLabel(label)
        }
        .onAppear { text = format(value) }
        .onChange(of: value) { _, newValue in text = format(newValue) }
    }

    private func format(_ number: Double) -> String {
        number == number.rounded() ? String(Int(number)) : String(format: "%.3g", number)
    }
}

// MARK: - Surface

/// The backgrounds of a style: tile patterns, and plain colors and gradients.
struct SurfaceStudioPane: View {
    enum Item: Hashable {
        case pattern(String)
        case fill(String)
    }

    let model: StyleStudioModel
    @State private var selection: Item?

    /// Without a catalog there is no editor for patterns.
    private var patterns: [String] { model.surface == nil ? [] : model.paintBindings }

    private var current: Item? {
        switch selection {
        case .pattern(let name)? where patterns.contains(name): selection
        case .fill(let id)? where model.palettes.fill(id) != nil: selection
        default: patterns.first.map(Item.pattern) ?? model.palettes.fills.first.map { .fill($0.id) }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                list
                Divider()
                Button("New Background", systemImage: "plus", action: add)
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .accessibilityIdentifier("surface.new")
            }
            .frame(width: 180)
            Divider()
            editor.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        List(selection: Binding(get: { current }, set: { selection = $0 })) {
            if !patterns.isEmpty {
                Section("Patterns") {
                    ForEach(patterns, id: \.self) { name in
                        Text(name).font(.body.monospaced()).tag(Item.pattern(name))
                    }
                }
            }
            if !model.palettes.fills.isEmpty {
                Section("Colors and Gradients") {
                    ForEach(model.palettes.fills) { fill in
                        FillRow(fill: fill, mode: model.previewMode).tag(Item.fill(fill.id))
                    }
                }
            }
        }
        .accessibilityLabel("Surfaces")
    }

    @ViewBuilder private var editor: some View {
        switch current {
        case .pattern(let name)?:
            if let surface = model.surface, let binding = try? surface.binding(name, in: model.sources) {
                SurfaceBindingEditor(model: model, surface: surface, binding: binding)
            } else {
                ContentUnavailableView("This pattern can’t be read", systemImage: "square.grid.3x3")
            }
        case .fill(let id)?:
            if let fill = model.palettes.fill(id) { FillEditor(model: model, fill: fill).id(id) }
        case nil:
            ContentUnavailableView("No Surfaces", systemImage: "square.grid.3x3",
                                   description: Text("This style has no patterns, colors or gradients for backgrounds."))
        }
    }

    private func add() {
        var added: String?
        model.edit { added = try $0.addFill("New Background", start: StudioSwatch(light: "#E6EEF0", dark: "#22343A")) }
        if let added { selection = .fill(added) }
    }
}

/// Tile surfaces: pattern by family, a color token per channel, cell size and placement.
/// Missing channels are named; channels the pattern doesn't use are kept and marked unused.
private struct SurfaceBindingEditor: View {
    let model: StyleStudioModel
    let surface: SurfaceStudio
    let binding: SurfaceStudio.Binding

    var body: some View {
        Form {
            Section("Pattern") {
                Picker("Pattern", selection: patternBinding) {
                    ForEach(surface.families, id: \.name) { family in
                        Section(family.name) {
                            ForEach(family.patterns, id: \.id) { pattern in
                                Text(pattern.label).tag(pattern.id)
                            }
                        }
                    }
                }
                .accessibilityLabel("Pattern")
                .accessibilityValue(binding.pattern.label)
                .accessibilityIdentifier("surface.pattern")
                LabeledContent("Catalog key", value: binding.pattern.key)
            }
            Section {
                ForEach(binding.channels, id: \.name) { channel in
                    Picker(selection: channelBinding(channel.name)) {
                        Text("None").tag(String?.none)
                        ForEach(model.tokens.colors) { token in
                            Text(token.id).tag(Optional(token.id))
                        }
                    } label: {
                        HStack {
                            Text(channel.name.capitalized)
                            switch channel.state {
                            case .missing:
                                Label("Missing", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange).labelStyle(.titleAndIcon).font(.caption)
                            case .unused:
                                Text("Unused").font(.caption).foregroundStyle(.secondary)
                            default:
                                EmptyView()
                            }
                        }
                    }
                    .accessibilityLabel("\(channel.name) channel")
                    .accessibilityValue(channelValue(channel))
                    .accessibilityIdentifier("surface.channel.\(channel.name)")
                }
            } header: {
                Text("Channels")
            } footer: {
                Text("Each channel the pattern draws needs a color token. Tiles are opaque: transparent colors are refused.")
            }
            Section("Placement") {
                PlacementField(label: "Anchor X", value: binding.placement.anchorX, step: 1) { set(\.anchorX, $0) }
                PlacementField(label: "Anchor Y", value: binding.placement.anchorY, step: 1) { set(\.anchorY, $0) }
                PlacementField(label: "Phase X", value: binding.placement.phaseX, step: 0.125) { set(\.phaseX, $0) }
                PlacementField(label: "Phase Y", value: binding.placement.phaseY, step: 0.125) { set(\.phaseY, $0) }
                PlacementField(label: "Rotation", value: binding.placement.rotation, step: 1) { set(\.rotation, $0) }
                Button("Reset Placement") {
                    model.edit { try $0.setTilePlacement(binding.name, TilePlacement()) }
                }
                .disabled(binding.placement == TilePlacement())
            }
        }
        .formStyle(.grouped)
    }

    private func channelValue(_ channel: SurfaceStudio.Channel) -> String {
        let token = channel.token?.description ?? "none"
        switch channel.state {
        case .missing: return "\(token), missing"
        case .unused: return "\(token), unused by this pattern"
        default: return token
        }
    }

    private var patternBinding: Binding<String> {
        Binding(get: { binding.pattern.id },
                set: { id in model.edit { try $0.setTile(binding.name, pattern: id, catalog: surface.catalog) } })
    }

    private func channelBinding(_ name: String) -> Binding<String?> {
        Binding(get: { binding.channels.first { $0.name == name }?.token?.description },
                set: { value in model.edit { try $0.setTileChannel(binding.name, channel: name, token: value.map { TokenPath($0) }) } })
    }

    private func set(_ keyPath: WritableKeyPath<TilePlacement, Double>, _ value: Double) {
        var placement = binding.placement
        placement[keyPath: keyPath] = value
        model.edit { try $0.setTilePlacement(binding.name, placement) }
    }
}

private struct PlacementField: View {
    let label: String
    let value: Double
    let step: Double
    let commit: (Double) -> Void

    var body: some View {
        LabeledContent(label) {
            NumberField(label: label, unit: label == "Rotation" ? "°" : (label.hasPrefix("Phase") ? "cells" : "px"),
                        value: value, step: step, minimum: nil, commit: commit)
        }
    }
}
#endif
