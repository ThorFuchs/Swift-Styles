#if canImport(SwiftUI)
import DocumentStyles
import SwiftUI

/// Edits a personal theme: its name, colors in light and dark, fonts, type
/// sizes and the style of each part of a document, with a live preview.
///
/// Every change goes through the edits of `StyleTheme` (`setColor`,
/// `setFont`, `updateStyle` …), so the theme stays valid: a change that
/// would break it is refused and explained. The editor doesn't store
/// anything itself; `save` does, for example with `ThemeLibrary.save`.
public struct ThemeEditorView: View {
    private let families: [String]
    private let save: (StyleTheme) throws -> StyleTheme
    @State private var theme: StyleTheme
    @State private var saved: StyleTheme
    @State private var section = ThemeEditorSection.colors
    @State private var mode = ThemeMode.light
    @State private var role = DocumentStyleRole.body
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    /// - Parameters:
    ///   - theme: A personal theme. Customize a built-in one into a copy
    ///     first.
    ///   - families: The font families to offer, such as the app's font
    ///     library and the system's fonts.
    ///   - save: Stores the theme and returns it as saved.
    public init(theme: StyleTheme, families: [String], save: @escaping (StyleTheme) throws -> StyleTheme) {
        self.families = families.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        self.save = save
        _theme = State(initialValue: theme)
        _saved = State(initialValue: theme)
    }

    private var isChanged: Bool { theme != saved || theme.revision == 0 }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(theme.name)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isChanged ? "Cancel" : "Done") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { store() }
                            .disabled(!isChanged)
                    }
                    ToolbarItem(placement: .principal) {
                        Picker("Colors", selection: $mode) {
                            Text("Light").tag(ThemeMode.light)
                            Text("Dark").tag(ThemeMode.dark)
                        }
                        .pickerStyle(.segmented)
                        .help("Edit and preview the light or the dark colors")
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 600)
        #endif
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            editor.frame(minWidth: 380, idealWidth: 420)
            Divider()
            preview.frame(minWidth: 380)
        }
        #else
        VStack(spacing: 0) {
            preview.frame(maxHeight: 280)
            Divider()
            editor
        }
        #endif
    }

    private var preview: some View {
        ThemePreview(theme: theme, mode: mode)
    }

    private var editor: some View {
        Form {
            Section {
                TextField(
                    "Name",
                    text: Binding(get: { theme.name }, set: { name in apply { try $0.rename(name) } }))
                TextField(
                    "Description",
                    text: Binding(
                        get: { theme.summary }, set: { summary in apply { try $0.setSummary(summary) } }),
                    axis: .vertical)
            }
            Section {
                Picker("Edit", selection: $section) {
                    ForEach(ThemeEditorSection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            switch section {
            case .colors: colors
            case .fonts: fonts
            case .sizes: sizes
            case .styles: styles
            }
            if let failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Colors

    private var colors: some View {
        Section {
            ForEach(theme.colors) { token in
                ThemeColorRow(
                    token: token, theme: theme, mode: mode,
                    setHex: { hex in apply { try $0.setColor(token.id, mode: mode, hex: hex) } },
                    setAlias: { target in apply { try $0.setAlias(token.id, to: target) } })
            }
        } header: {
            Text(mode == .light ? "Light Colors" : "Dark Colors")
        } footer: {
            Text("A color can follow another one, so changing that one changes both.")
        }
    }

    // MARK: Fonts

    private var fonts: some View {
        Section {
            ForEach(theme.fonts) { font in
                ThemeFontRow(
                    font: font, families: families,
                    set: { family, fallback in apply { try $0.setFont(font.id, family: family, fallback: fallback) } })
            }
        } header: {
            Text("Fonts")
        } footer: {
            Text("When a font isn’t installed, a font of the fallback kind is used instead.")
        }
    }

    // MARK: Sizes

    private var sizes: some View {
        ForEach(ThemeScaleKind.allCases) { kind in
            let steps = theme.scales(of: kind)
            if !steps.isEmpty {
                Section(kind.title) {
                    ForEach(steps) { step in
                        ThemeScaleRow(
                            step: step,
                            set: { value, unit in apply { try $0.setScale(step.id, value: value, unit: unit) } })
                    }
                }
            }
        }
    }

    // MARK: Styles

    @ViewBuilder private var styles: some View {
        Section {
            Picker("Part", selection: $role) {
                ForEach(StyleTheme.editableRoles) { Text($0.title).tag($0) }
            }
        } footer: {
            Text("Settings left on Default come from the base text or the app.")
        }
        let style = theme.style(for: role) ?? ThemeRoleStyle(role: role)
        Section(role.title) {
            referencePicker(
                "Font", selection: style.fontRef,
                options: theme.fonts.map { ReferenceOption(id: $0.id, label: "\($0.label) (\($0.family))") }
            ) { ref in update { $0.fontRef = ref } }
            referencePicker(
                "Color", selection: style.foregroundRef,
                options: theme.colors.map { ReferenceOption(id: $0.id, label: $0.label) }
            ) {
                ref in update { $0.foregroundRef = ref }
            }
            referencePicker(
                "Size", selection: style.sizeRef,
                options: theme.scales(of: .typeSize).map {
                    ReferenceOption(id: $0.id, label: "\($0.label) (\(Self.format($0)))")
                }
            ) { ref in update { $0.sizeRef = ref } }
            referencePicker(
                "Background", selection: style.surfaceRef,
                options: theme.surfaces.map { ReferenceOption(id: $0.id, label: $0.label) }
            ) { ref in update { $0.surfaceRef = ref } }
            optionPicker("Weight", selection: style.text?.weight, options: StyleFontWeight.allCases) { weight in
                update { $0.text = Self.text($0.text) { $0.weight = weight } }
            }
            optionPicker("Slant", selection: style.text?.slant, options: StyleFontSlant.allCases) { slant in
                update { $0.text = Self.text($0.text) { $0.slant = slant } }
            }
            optionPicker("Decoration", selection: style.text?.decoration, options: StyleTextDecoration.allCases) {
                decoration in update { $0.text = Self.text($0.text) { $0.decoration = decoration } }
            }
        }
    }

    private func referencePicker(
        _ title: String, selection: String?, options: [ReferenceOption],
        set: @escaping (String?) -> Void
    ) -> some View {
        Picker(title, selection: Binding(get: { selection ?? "" }, set: { set($0.isEmpty ? nil : $0) })) {
            Text("Default").tag("")
            ForEach(options) { option in Text(option.label).tag(option.id) }
        }
    }

    private func optionPicker<Option: RawRepresentable & Hashable>(
        _ title: String, selection: Option?, options: [Option], set: @escaping (Option?) -> Void
    ) -> some View where Option.RawValue == String {
        Picker(title, selection: Binding(get: { selection?.rawValue ?? "" }, set: { set(Option(rawValue: $0)) })) {
            Text("Default").tag("")
            ForEach(options, id: \.rawValue) { option in Text(option.rawValue.capitalized).tag(option.rawValue) }
        }
    }

    private static func text(
        _ current: SemanticTextOverrides?, _ change: (inout SemanticTextOverrides) -> Void
    ) -> SemanticTextOverrides {
        var text = current ?? SemanticTextOverrides()
        change(&text)
        return text
    }

    static func format(_ step: ThemeScale) -> String {
        let number = step.value.formatted(.number.precision(.fractionLength(0...3)))
        return step.unit == .ratio ? "\(number)×" : "\(number) \(step.unit.rawValue)"
    }

    // MARK: Changes

    private func update(_ change: @escaping (inout ThemeRoleStyle) -> Void) {
        let role = self.role
        apply { try $0.updateStyle(role, change) }
    }

    private func apply(_ change: (inout StyleTheme) throws -> Void) {
        do {
            try change(&theme)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func store() {
        do {
            let stored = try save(theme)
            theme = stored
            saved = stored
            failure = nil
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// A resource a style can refer to.
struct ReferenceOption: Identifiable {
    let id: String
    let label: String
}

/// What the editor shows.
enum ThemeEditorSection: String, CaseIterable, Identifiable {
    case colors, fonts, sizes, styles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .colors: "Colors"
        case .fonts: "Fonts"
        case .sizes: "Sizes"
        case .styles: "Text Styles"
        }
    }
}

extension ThemeScaleKind {
    /// The name of the kind in the editor.
    var title: String {
        switch self {
        case .typeSize: "Type Sizes"
        case .spacing: "Spacing"
        case .leading: "Line Height"
        case .measure: "Line Length"
        }
    }
}

/// One color: a well and its hex value, or the color it follows.
private struct ThemeColorRow: View {
    let token: ThemeColor
    let theme: StyleTheme
    let mode: ThemeMode
    let setHex: (String) -> Void
    let setAlias: (String?) -> Void
    @State private var text = ""

    private var value: String { theme.color(token.id, mode: mode) ?? "#000000" }

    var body: some View {
        HStack(spacing: 10) {
            ColorPicker(
                token.label,
                selection: Binding(get: { Color(themeHex: value) }, set: { setHex($0.themeHex) }),
                supportsOpacity: false)
            Spacer(minLength: 8)
            Menu {
                Button("Own Color") { setAlias(nil) }
                Divider()
                ForEach(theme.colors.filter { $0.id != token.id }) { other in
                    Button("Same as \(other.label)") { setAlias(other.id) }
                }
            } label: {
                Text(token.alias.flatMap { id in theme.colors.first { $0.id == id }?.label }.map { "= \($0)" } ?? "Own")
            }
            .fixedSize()
            .help("Let this color follow another one")
            TextField("Hex", text: $text)
                .font(.body.monospaced())
                .frame(width: 92)
                .onSubmit { setHex(text) }
                .onAppear { text = value }
                .onChange(of: value) { _, next in text = next }
                .disabled(token.alias != nil)
        }
    }
}

/// One font of the theme: its family and the kind to fall back to.
private struct ThemeFontRow: View {
    let font: ThemeFont
    let families: [String]
    let set: (String, GenericFontFamily) -> Void
    @State private var family = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(font.label).font(.headline)
                Spacer()
                Text("The quick brown fox")
                    .font(.custom(font.family, size: 15))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack {
                TextField("Family", text: $family)
                    .onSubmit { set(family, font.generic) }
                    .onAppear { family = font.family }
                    .onChange(of: font.family) { _, next in family = next }
                Menu("Choose") {
                    ForEach(families, id: \.self) { name in
                        Button(name) { set(name, font.generic) }
                    }
                }
                .fixedSize()
                .disabled(families.isEmpty)
                Picker(
                    "Fallback",
                    selection: Binding(get: { font.generic }, set: { set(font.family, $0) })
                ) {
                    Text("Serif").tag(GenericFontFamily.serif)
                    Text("Sans Serif").tag(GenericFontFamily.sansSerif)
                    Text("Monospaced").tag(GenericFontFamily.monospace)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        .padding(.vertical, 2)
    }
}

/// One step of a scale: its value and unit.
private struct ThemeScaleRow: View {
    let step: ThemeScale
    let set: (Double, ThemeScaleUnit) -> Void

    private var increment: Double {
        switch step.unit {
        case .px: 1
        case .rem: 0.0625
        case .ratio: 0.05
        }
    }

    var body: some View {
        HStack {
            Text(step.label)
            Spacer()
            TextField(
                step.label,
                value: Binding(get: { step.value }, set: { set($0, step.unit) }),
                format: .number.precision(.fractionLength(0...3))
            )
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            Stepper(
                step.label,
                onIncrement: { set(step.value + increment, step.unit) },
                onDecrement: { set(step.value - increment, step.unit) }
            )
            .labelsHidden()
            if step.kind.acceptedUnits.count > 1 {
                Picker(
                    "Unit",
                    selection: Binding(
                        get: { step.unit },
                        set: { unit in set(Self.convert(step.value, from: step.unit, to: unit), unit) })
                ) {
                    ForEach(step.kind.acceptedUnits, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            } else {
                Text("×").foregroundStyle(.secondary)
            }
        }
    }

    /// Keeps the length when the unit changes: 1 rem is 16 px.
    static func convert(_ value: Double, from: ThemeScaleUnit, to: ThemeScaleUnit) -> Double {
        switch (from, to) {
        case (.px, .rem): (value / 16 * 1000).rounded() / 1000
        case (.rem, .px): (value * 16).rounded()
        default: value
        }
    }
}

extension Color {
    /// A color from `#RRGGBB`.
    init(themeHex hex: String) {
        let rgb = ThemeHex.rgb(hex) ?? 0
        self.init(
            .sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }

    /// The color as `#RRGGBB` in sRGB.
    var themeHex: String {
        let resolved = resolve(in: EnvironmentValues())
        func byte(_ value: Float) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return ThemeHex.hex(byte(resolved.red) << 16 | byte(resolved.green) << 8 | byte(resolved.blue))
    }
}
#endif
