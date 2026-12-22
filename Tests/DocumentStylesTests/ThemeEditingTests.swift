import DocumentStyles
import Foundation
import Testing

@Suite struct ThemeEditingTests {
    private var personal: StyleTheme { BuiltinThemes.all[0].customizedCopy(name: "Mine") }

    @Test func builtInThemesCantBeEdited() {
        var theme = BuiltinThemes.all[0]
        #expect(throws: StyleThemeError.self) { try theme.rename("Other") }
        #expect(theme == BuiltinThemes.all[0])
    }

    @Test func colorEditsNormalizeAndKeepTheOtherMode() throws {
        var theme = personal
        let dark = theme.color("color/accent", mode: .dark)
        try theme.setColor("color/accent", mode: .light, hex: "#0a5c63")
        #expect(theme.color("color/accent", mode: .light) == "#0A5C63")
        #expect(theme.color("color/accent", mode: .dark) == dark)
    }

    @Test func editingAnAliasedColorUnlinksItWithItsLook() throws {
        var theme = personal
        let aliased = try #require(theme.colors.first { $0.alias != nil })
        let dark = theme.color(aliased.id, mode: .dark)
        try theme.setColor(aliased.id, mode: .light, hex: "#112233")
        let token = try #require(theme.colors.first { $0.id == aliased.id })
        #expect(token.alias == nil)
        #expect(token.light == "#112233")
        #expect(token.dark == dark)
    }

    @Test func aliasesCanBeSetAndRemovedButNotCircular() throws {
        var theme = personal
        try theme.setAlias("color/muted", to: "color/ink")
        #expect(theme.color("color/muted", mode: .dark) == theme.color("color/ink", mode: .dark))
        let before = theme
        #expect(throws: StyleThemeError.self) { try theme.setAlias("color/ink", to: "color/muted") }
        #expect(theme == before)
        try theme.setAlias("color/muted", to: nil)
        let token = try #require(theme.colors.first { $0.id == "color/muted" })
        #expect(token.alias == nil)
        #expect(token.light == theme.color("color/ink", mode: .light))
    }

    @Test func invalidEditsChangeNothing() throws {
        var theme = personal
        let before = theme
        #expect(throws: StyleThemeError.self) { try theme.setColor("color/accent", mode: .dark, hex: "red") }
        #expect(throws: StyleThemeError.self) { try theme.setColor("color/none", mode: .dark, hex: "#000000") }
        #expect(throws: StyleThemeError.self) { try theme.rename("   ") }
        #expect(throws: StyleThemeError.self) { try theme.setFont(theme.fonts[0].id, family: "", fallback: .serif) }
        let size = try #require(theme.scales(of: .typeSize).first)
        #expect(throws: StyleThemeError.self) { try theme.setScale(size.id, value: 500) }
        #expect(throws: StyleThemeError.self) { try theme.setScale(size.id, value: 16, unit: .ratio) }
        #expect(theme == before)
    }

    @Test func fontsAndScalesChange() throws {
        var theme = personal
        let font = theme.fonts[0]
        try theme.setFont(font.id, family: " Source Serif 4 ", fallback: .serif)
        #expect(theme.font(font.id)?.family == "Source Serif 4")
        #expect(theme.fontFamilies.contains("Source Serif 4"))
        let size = try #require(theme.scales(of: .typeSize).first)
        try theme.setScale(size.id, value: 1.25, unit: .rem)
        let changed = try #require(theme.scales.first { $0.id == size.id })
        #expect(changed.value == 1.25)
        #expect(changed.unit == .rem)
        let resolved = try ResolvedTheme(theme)
        #expect(!resolved.light.styles.isEmpty)
    }

    @Test func roleStylesAddChangeAndDropEmptyOverrides() throws {
        var theme = personal
        try theme.updateStyle(.h2) { $0.text = SemanticTextOverrides(weight: .bold, slant: .italic) }
        #expect(theme.style(for: .h2)?.text?.weight == .bold)
        // Raised only as far as the style needs, so older apps still read it.
        #expect(theme.formatVersion == 3)
        try theme.updateStyle(.h2) { $0.text = SemanticTextOverrides() }
        #expect(theme.style(for: .h2)?.text == nil)

        try theme.updateStyle(.strong) { $0.foregroundRef = "color/accent" }
        #expect(theme.style(for: .strong)?.foregroundRef == "color/accent")
        try theme.updateStyle(.strong) { $0.foregroundRef = nil }
        #expect(theme.style(for: .strong) == nil)

        let before = theme
        #expect(throws: StyleThemeError.self) { try theme.updateStyle(.body) { $0.fontRef = "font/none" } }
        #expect(theme == before)
    }

    @Test func editedThemeSavesAndProjects() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ThemeLibrary(root: root)
        var theme = try library.save(personal)
        try theme.setColor("color/accent", mode: .light, hex: "#AA3300")
        let saved = try library.save(theme)
        #expect(saved.revision == 2)
        #expect(library.theme(saved.id)?.color("color/accent", mode: .light) == "#AA3300")
        let module = TypstThemeProjector.module(for: try ResolvedTheme(saved))
        #expect(module.source.lowercased().contains("aa3300"))
    }
}
