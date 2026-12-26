// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import SwiftUI

/// The palettes of a style. A new one starts from a harmony; its colors can then be edited one by one,
/// replaced from another harmony or from a bundled palette.
struct PaletteStudioPane: View {
    let model: StyleStudioModel
    @State private var selection: String?

    private var current: PaletteStudio.Palette? {
        selection.flatMap(model.palettes.palette) ?? model.palettes.palettes.first
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { current?.id }, set: { selection = $0 })) {
                    ForEach(model.palettes.palettes) { palette in
                        PaletteRow(palette: palette, mode: model.previewMode).tag(palette.id)
                    }
                }
                .accessibilityLabel("Palettes")
                Divider()
                Button("New Palette", systemImage: "plus", action: add)
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .accessibilityIdentifier("palette.new")
            }
            .frame(width: 180)
            Divider()
            editor.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var editor: some View {
        if let palette = current {
            PaletteEditor(model: model, palette: palette).id(palette.id)
        } else {
            ContentUnavailableView("No Palettes", systemImage: "swatchpalette",
                                   description: Text("A palette holds the colors of data series in charts and diagrams."))
        }
    }

    private func add() {
        var added: String?
        model.edit { added = try $0.addPalette("New Palette", ColorHarmony.triadic.swatches(base: "#0F666E", count: 6)) }
        if let added { selection = added }
    }
}

private struct PaletteRow: View {
    let palette: PaletteStudio.Palette
    let mode: ThemeMode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(palette.label).lineLimit(1)
            PaletteStrip(palette.swatches, mode: mode).frame(height: 12)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(palette.label), \(palette.colors.count) colors")
    }
}

private struct PaletteEditor: View {
    let model: StyleStudioModel
    let palette: PaletteStudio.Palette

    var body: some View {
        Form {
            Section {
                NameField(name: palette.label, identifier: "palette.name") { name in
                    model.edit { try $0.setPaletteLabel(palette.id, name) }
                }
                PaletteModes(swatches: palette.swatches, page: model.page)
                PaletteFindings(swatches: palette.swatches, page: model.page)
                LabeledContent("Used by", value: users)
            } header: {
                Text(palette.id)
            } footer: {
                Text("Choose the palette for a role under Styles.")
            }
            colors
            replacement
            Section {
                Button("Remove Palette", role: .destructive) { model.edit { try $0.removePalette(palette.id) } }
                    .accessibilityIdentifier("palette.remove")
            }
        }
        .formStyle(.grouped)
    }

    private var users: String {
        let roles = DocumentStyleRole.allCases.filter { role in
            model.roles.map { $0.value(.palette, of: $0.style(for: role)).value == palette.id } ?? false
        }
        return roles.isEmpty ? "No role" : roles.map(\.title).joined(separator: ", ")
    }

    private var colors: some View {
        Section {
            ForEach(palette.colors.indices, id: \.self) { index in
                PaletteColorRow(model: model, palette: palette, index: index)
            }
            Menu("Add Color") {
                Button("New Color") { addColor() }
                Divider()
                ForEach(model.tokens.colors) { token in
                    Button(token.id) { model.edit { try $0.addPaletteColor(palette.id, token: token.path) } }
                }
            }
            .disabled(palette.colors.count >= ColorHarmony.counts.upperBound)
            .accessibilityIdentifier("palette.add-color")
        } header: {
            Text("Colors")
        } footer: {
            Text("The first color is used first. Marks in a chart need a contrast of 3:1 with the page.")
        }
    }

    private var replacement: some View {
        Section {
            HarmonyPicker(base: palette.swatches.first?.light, count: palette.colors.count) { swatches in
                model.edit { try $0.replacePalette(palette.id, swatches) }
            }
            if let presets = ColorPresets.bundled {
                Menu("Use a Bundled Palette") {
                    ForEach(presets.palettes) { preset in
                        Button(preset.title) { model.edit { try $0.replacePalette(palette.id, preset.swatches) } }
                    }
                }
                .accessibilityIdentifier("palette.bundled")
            }
        } header: {
            Text("Replace All Colors")
        } footer: {
            Text("The name stays, so every role with this palette shows the new colors.")
        }
    }

    private func addColor() {
        let swatch = palette.swatches.last ?? StudioSwatch(light: "#0F666E", dark: "#80C0C8")
        model.edit { try $0.addPaletteColor(palette.id, swatch) }
    }
}

private struct PaletteColorRow: View {
    let model: StyleStudioModel
    let palette: PaletteStudio.Palette
    let index: Int

    var body: some View {
        let color = palette.colors[index]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(index + 1)").font(.body.monospacedDigit()).foregroundStyle(.secondary)
                Text(title(color)).lineLimit(1)
                Spacer(minLength: 4)
                button("Move Up", "arrow.up", enabled: index > 0) { try $0.movePaletteColor(palette.id, from: index, to: index - 1) }
                button("Move Down", "arrow.down", enabled: index < palette.colors.count - 1) {
                    try $0.movePaletteColor(palette.id, from: index, to: index + 1)
                }
                button("Remove", "minus.circle", enabled: palette.colors.count > ColorHarmony.counts.lowerBound) {
                    try $0.removePaletteColor(palette.id, at: index)
                }
            }
            TokenColorEditor(model: model, path: color.token, minimumContrast: PaletteFinding.minimumContrast)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Color \(index + 1)")
    }

    private func title(_ color: PaletteStudio.Color) -> String {
        if let name = color.swatch?.name, !name.isEmpty { return name }
        return color.token.description
    }

    private func button(_ title: String, _ image: String, enabled: Bool,
                        _ change: @escaping (inout StyleProjectDraft) throws -> Void) -> some View {
        Button(title, systemImage: image) { model.edit(change) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(!enabled)
            .help(title)
            .accessibilityLabel("\(title) color \(index + 1)")
    }
}

/// Light and dark of one color token, or the note that it is missing.
struct TokenColorEditor: View {
    let model: StyleStudioModel
    let path: TokenPath
    var minimumContrast: Double?

    var body: some View {
        if let token = model.tokens[path], token.kind == .color {
            HStack(alignment: .top, spacing: 16) {
                ForEach(token.isShared ? [ThemeMode.light] : ThemeMode.allCases, id: \.self) { mode in
                    ColorSlotEditor(model: model, token: token, mode: mode, minimumContrast: minimumContrast)
                }
            }
        } else {
            Label("\(path.description) is missing", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}

/// A name that Return commits.
struct NameField: View {
    let name: String
    let identifier: String
    let commit: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField("Name", text: $text)
            .onSubmit {
                if text != name { commit(text) }
                text = name
            }
            .onAppear { text = name }
            .onChange(of: name) { _, value in text = value }
            .accessibilityLabel("Name")
            .accessibilityIdentifier(identifier)
    }
}

/// A contrast ratio, orange when it is too low.
struct ContrastLabel: View {
    let ratio: Double
    let minimum: Double
    /// What the color is compared with, such as “the page”.
    let subject: String

    var body: some View {
        let enough = ratio >= minimum
        let needed = minimum == minimum.rounded() ? "\(Int(minimum))" : "\(minimum)"
        Text(String(format: "%.2f:1", ratio))
            .font(.caption.monospacedDigit())
            .foregroundStyle(enough ? Color.secondary : Color.orange)
            .accessibilityLabel(String(format: "Contrast with \(subject) %.1f to 1", ratio) + (enough ? "" : ", below \(needed)"))
    }
}

// MARK: - Views for any host

/// The colors of a palette side by side.
public struct PaletteStrip: View {
    private let swatches: [StudioSwatch]
    private let mode: ThemeMode

    public init(_ swatches: [StudioSwatch], mode: ThemeMode) {
        self.swatches = swatches
        self.mode = mode
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(swatches.indices, id: \.self) { index in
                Rectangle().fill(Color(themeHex: swatches[index][mode]))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode == .light ? "Light colors" : "Dark colors")
        .accessibilityValue(swatches.map { $0[mode] }.joined(separator: ", "))
    }
}

/// Both modes of a palette, each on its page color.
struct PaletteModes: View {
    let swatches: [StudioSwatch]
    let page: StudioSwatch

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ThemeMode.allCases, id: \.self) { mode in
                PaletteStrip(swatches, mode: mode)
                    .frame(height: 36)
                    .padding(8)
                    .background(Color(themeHex: page[mode]), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            }
        }
    }
}

/// What is hard to read in a palette, one line per mode and kind.
struct PaletteFindings: View {
    let swatches: [StudioSwatch]
    let page: StudioSwatch

    var body: some View {
        ForEach(lines, id: \.self) { line in
            Label(line, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
        }
    }

    private var lines: [String] {
        let findings = PaletteFinding.check(swatches, page: page)
        return ThemeMode.allCases.flatMap { mode -> [String] in
            var weak: [String] = [], repeated: [String] = []
            for finding in findings where finding.mode == mode {
                switch finding {
                case .lowContrast(let index, _, _): weak.append("\(index + 1)")
                case .repeated(let index, let first, _): repeated.append("\(index + 1) and \(first + 1)")
                }
            }
            let name = mode == .light ? "Light" : "Dark"
            return (weak.isEmpty ? [] : ["\(name): less than 3:1 with the page: \(weak.joined(separator: ", "))"])
                + (repeated.isEmpty ? [] : ["\(name): the same color: \(repeated.joined(separator: "; "))"])
        }
    }
}

/// Makes a palette from one base color: harmony, number of colors, a preview of both modes and a
/// button that hands the colors over. Nothing changes before the button.
public struct HarmonyPicker: View {
    private let onUse: ([StudioSwatch]) -> Void
    private let counts: ClosedRange<Int>
    @State private var base: String
    @State private var harmony = ColorHarmony.triadic
    @State private var count: Int

    /// - Parameters:
    ///   - base: The color to start with, `#RRGGBB`.
    ///   - count: The number of colors to start with.
    ///   - counts: The numbers on offer, at most 2 to 16. An app that adds colors of its own leaves room for them.
    public init(base: String? = nil, count: Int = 6, counts: ClosedRange<Int> = ColorHarmony.counts,
                onUse: @escaping ([StudioSwatch]) -> Void) {
        let counts = counts.clamped(to: ColorHarmony.counts)
        self.onUse = onUse
        self.counts = counts
        let start = base ?? "#0F666E"
        _base = State(initialValue: start)
        _count = State(initialValue: min(max(count, counts.lowerBound), counts.upperBound))
    }

    private var swatches: [StudioSwatch]? { try? harmony.swatches(base: base, count: count) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Base Color")
                Spacer()
                HexColorField(label: "Base Color", hex: base, identifier: "harmony.base") { base = $0 }
            }
            Picker("Harmony", selection: $harmony) {
                ForEach(ColorHarmony.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityLabel("Harmony")
            .accessibilityIdentifier("harmony.kind")
            Stepper("\(count) Colors", value: $count, in: counts)
                .accessibilityLabel("Number of Colors")
                .accessibilityValue("\(count)")
                .accessibilityIdentifier("harmony.count")
            if let swatches {
                PaletteStrip(swatches, mode: .light).frame(height: 24)
                PaletteStrip(swatches, mode: .dark).frame(height: 24)
            } else {
                Text("A gray has no hue. Choose Monochromatic or another base color.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Button("Use These Colors") { if let swatches { onUse(swatches) } }
                .disabled(swatches == nil)
                .accessibilityIdentifier("harmony.use")
        }
    }
}

/// A color well and its hex. Return commits the text; text that isn't a color goes back.
struct HexColorField: View {
    let label: String
    let hex: String
    let identifier: String
    let commit: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 6) {
            ColorPicker(label, selection: Binding(get: { Color(themeHex: hex) }, set: { commit($0.themeHex) }), supportsOpacity: false)
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue(hex)
            TextField("Hex", text: $text)
                .labelsHidden()
                .font(.body.monospaced())
                .frame(width: 84)
                .onSubmit(submit)
                .accessibilityLabel("\(label) hex")
                .accessibilityIdentifier(identifier)
        }
        .onAppear { text = hex }
        .onChange(of: hex) { _, value in text = value }
    }

    private func submit() {
        guard let rgb = StudioColor.components(text) else {
            text = hex
            return
        }
        text = StudioColor.hex(rgb)
        commit(text)
    }
}
#endif
