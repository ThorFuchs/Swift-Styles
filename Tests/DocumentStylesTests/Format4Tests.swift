import DocumentStyles
import Foundation
import Testing

/// A format-4 theme: a palette, a math font and rich-content roles.
private func makeRichTheme() -> StyleTheme {
    StyleTheme(
        name: "Rich",
        fonts: [
            ThemeFont(id: "font/body", label: "Body", family: "Literata", fallback: .serif),
            ThemeFont(id: "font/code", label: "Code", family: "JetBrains Mono", fallback: .monospace),
            ThemeFont(id: "font/math", label: "Math", family: "STIX Two Math", fallback: .serif),
        ],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#101010"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
            ThemeColor(id: "color/accent", label: "Accent", light: "#0055AA", dark: "#88BBFF"),
            ThemeColor(id: "color/rule", label: "Rule", light: "#CCCCCC", dark: "#444444"),
        ],
        surfaces: [ThemeSurface(id: "surface/code", label: "Code", light: "#F0F0F0", dark: "#202020")],
        scales: [
            ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
            ThemeScale(id: "scale/small", label: "Small", kind: .typeSize, value: 13),
            ThemeScale(id: "scale/gap", label: "Gap", kind: .spacing, value: 24),
            ThemeScale(id: "scale/figure", label: "Figure", kind: .measure, value: 640),
        ],
        palettes: [
            ThemePalette(
                id: "palette/categorical", label: "Series", light: ["#0055aa", "#AA5500", "#00AA55"],
                dark: ["#88BBFF", "#FFBB88", "#88FFBB"])
        ],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ThemeRoleStyle(role: .code, fontRef: "font/code"),
            ThemeRoleStyle(role: .inlineCode, sizeRef: "scale/small", surfaceRef: "surface/code"),
            ThemeRoleStyle(role: .displayMath, fontRef: "font/math", foregroundRef: "color/accent"),
            ThemeRoleStyle(role: .inlineMath, fontRef: "font/math"),
            ThemeRoleStyle(
                role: .diagram, fontRef: "font/body",
                layout: SemanticLayoutBindings(measureRef: "scale/figure", before: .token("scale/gap")),
                paletteRef: "palette/categorical"),
            ThemeRoleStyle(role: .figureCaption, sizeRef: "scale/small"),
        ])
}

@Suite("Format 4")
struct Format4Tests {
    @Test func olderThemesReadAndWriteUnchanged() throws {
        let petrol = try #require(BuiltinThemes.all.first)
        let json = try #require(String(data: try petrol.jsonData(), encoding: .utf8))
        #expect(!json.contains("palettes"))
        #expect(!json.contains("paletteRef"))
        let read = try StyleTheme.decode(try petrol.jsonData())
        #expect(read == petrol)
        #expect(read.formatVersion == 1)
        #expect(petrol.customizedCopy().formatVersion == 3)
    }

    @Test func richThemeRoundTripsAndNeedsFormat4() throws {
        let theme = try makeRichTheme().validated()
        #expect(theme.requiredFormatVersion == 4)
        #expect(theme.palettes[0].light[0] == "#0055AA")
        #expect(try StyleTheme.decode(try theme.jsonData()) == theme)

        var old = theme
        old.formatVersion = 3
        #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }

        var missing = theme
        missing.styles[6].paletteRef = "palette/none"
        #expect(throws: StyleThemeError.missingReference("palette/none")) { try missing.validated() }

        var short = theme
        short.palettes[0].dark.removeLast()
        #expect(throws: StyleThemeError.invalidResource("palette/categorical")) { try short.validated() }

        var surface = theme
        surface.styles.append(ThemeRoleStyle(role: .inlineMath, surfaceRef: "surface/code"))
        surface.styles.remove(at: 5)
        #expect(throws: StyleThemeError.invalidRole("math.inline")) { try surface.validated() }
    }

    @Test func roleIDsMatchTheSemanticProfile() {
        // The IDs SwiftUI-MD's semantic style contract uses for profile v2.
        let profile = [
            "strikethrough", "inline-code", "thematic-break", "list.task-item", "list.marker.checked",
            "list.marker.unchecked", "table", "table.header-row", "table.body-row", "table.body-cell", "image",
            "math.inline", "math.display", "diagram", "renderer-diagnostic", "unsupported-content-placeholder",
            "footnote", "footnote.reference",
        ]
        for id in profile {
            #expect(DocumentStyleRole(rawValue: id)?.requiresFormat4 == true, "\(id)")
        }
        #expect(DocumentStyleRole.figureCaption.rawValue == "figure.caption")
        #expect(!DocumentStyleRole.orderedMarker.requiresFormat4)
    }

    @Test func richRolesResolveWithProfileDefaults() throws {
        let resolved = try ResolvedTheme(makeRichTheme())
        let light = resolved.light
        #expect(light.style(for: .inlineCode).font?.family == "JetBrains Mono")
        #expect(light.style(for: .inlineCode).size == ThemeLength(13))
        #expect(light.style(for: .inlineCode).surface == .solid(ThemeColorValue(rgb: 0xF0F0F0)))
        #expect(light.style(for: .thematicBreak).foreground == light.rule)
        #expect(light.style(for: .table).foreground == light.rule)
        #expect(light.style(for: .strikethrough).text.decoration == .lineThrough)
        #expect(light.style(for: .figureCaption).foreground == light.muted)
        #expect(light.style(for: .checkedMarker).foreground == light.ink)
        #expect(light.style(for: .uncheckedMarker).surface == .solid(light.paper))
        #expect(light.style(for: .table).layout.before == ThemeLength(0))

        let math = light.style(for: .displayMath)
        #expect(math.font?.family == "STIX Two Math")
        #expect(math.foreground == light.accent)
        #expect(math.layout.alignment == .center)
        #expect(math.layout.before == light.paragraphSpacing)

        let diagram = light.style(for: .diagram)
        #expect(diagram.layout.measure == ThemeLength(640))
        #expect(diagram.layout.before == ThemeLength(24))
        #expect(diagram.layout.after == light.paragraphSpacing)
        #expect(diagram.palette?.map(\.hex) == ["#0055AA", "#AA5500", "#00AA55"])
        #expect(resolved.dark.palette.map(\.hex) == ["#88BBFF", "#FFBB88", "#88FFBB"])
    }

    @Test func inlineCodeFollowsTheBodyByDefault() throws {
        let petrol = try ResolvedTheme(#require(BuiltinThemes.all.first))
        let inline = petrol.light.style(for: .inlineCode)
        #expect(inline.size == ThemeLength(15))
        #expect(inline.surface == .solid(petrol.light.code))
        #expect(inline.font == petrol.light.style(for: .code).font)
    }

    @Test func themesWithoutPaletteGetTheAccentFirst() throws {
        let petrol = try ResolvedTheme(#require(BuiltinThemes.all.first))
        #expect(petrol.light.palette.first == petrol.light.accent)
        #expect(petrol.light.palette.count == 8)
        #expect(Set(petrol.light.palette.map(\.hex)).count == 8)
        #expect(petrol.light.style(for: .diagram).palette == petrol.light.palette)
    }

    @Test func documentOverridesChangeTheThemeAndItsIdentity() throws {
        let theme = makeRichTheme()
        let plain = try ResolvedTheme(theme)
        #expect(plain.styleIdentity.count == 64)
        #expect(try ResolvedTheme(theme).styleIdentity == plain.styleIdentity)

        let frontMatter = """
            {"theme": "Rich",
             "colors": {"color/accent": {"light": "#aa0000", "dark": "#ff8888"}},
             "fonts": {"font/body": "Source Serif 4"},
             "scales": {"scale/body": 18},
             "styles": {"heading.1": {"foregroundRef": "color/accent"},
                        "diagram": {"layout": {"alignment": "start"}}}}
            """
        let overrides = try JSONDecoder().decode(DocumentStyleOverrides.self, from: Data(frontMatter.utf8))
        #expect(overrides.theme == "Rich")
        let changed = try ResolvedTheme(theme, overrides: overrides)
        #expect(changed.styleIdentity != plain.styleIdentity)
        #expect(changed.id == plain.id)
        #expect(changed.light.accent.hex == "#AA0000")
        #expect(changed.light.style(for: .h1).foreground?.hex == "#AA0000")
        #expect(changed.light.style(for: .body).font?.family == "Source Serif 4")
        #expect(changed.light.style(for: .body).size == ThemeLength(18))
        let diagram = changed.light.style(for: .diagram)
        #expect(diagram.layout.alignment == .start)
        #expect(diagram.layout.measure == ThemeLength(640))

        // Only the changes count, not how the theme was named.
        var renamed = overrides
        renamed.theme = "Another Name"
        #expect(try ResolvedTheme(theme, overrides: renamed).styleIdentity == changed.styleIdentity)
        #expect(try ResolvedTheme(theme, overrides: .init(theme: "Rich")).styleIdentity == plain.styleIdentity)
    }

    @Test func overridesMustNameTheModel() {
        let theme = makeRichTheme()
        #expect(throws: StyleThemeError.missingReference("color/nope")) {
            try theme.applying(.init(colors: ["color/nope": .init(light: "#000000", dark: "#FFFFFF")]))
        }
        #expect(throws: StyleThemeError.invalidRole("h1")) {
            try theme.applying(.init(styles: ["h1": .init(foregroundRef: "color/accent")]))
        }
        #expect(throws: StyleThemeError.invalidColor("red")) {
            try theme.applying(.init(colors: ["color/accent": .init(light: "red", dark: "#FFFFFF")]))
        }
        #expect(throws: StyleThemeError.invalidResource("scale/body")) {
            try theme.applying(.init(scales: ["scale/body": 500]))
        }
    }

    @Test func overridesRaiseTheFormatOnlyWhenNeeded() throws {
        let petrol = try #require(BuiltinThemes.all.first)
        let colored = try petrol.applying(.init(colors: ["color/accent": .init(light: "#112233", dark: "#445566")]))
        #expect(colored.formatVersion == 1)
        let rich = try petrol.applying(.init(styles: ["math.display": .init(foregroundRef: "color/accent")]))
        #expect(rich.formatVersion == 4)
    }

    @Test func cssStylesRichContent() throws {
        let css = CSSThemeProjector.stylesheet(for: try ResolvedTheme(makeRichTheme()), mode: .light)
        #expect(css.contains("--theme-palette-1: #0055AA;"))
        #expect(css.contains("main :not(pre) > code { font-family: 'JetBrains Mono', monospace; font-size: 13px;"))
        #expect(css.contains("background: #F0F0F0;"))
        #expect(css.contains("main .math.display { font-family: 'STIX Two Math', serif; color: #0055AA;"))
        #expect(css.contains("main .diagram {"))
        #expect(css.contains("max-width: 640px; margin-inline: auto;"))
        #expect(css.contains("main hr { border-color: #CCCCCC;"))
        #expect(css.contains("main table { border-color: #CCCCCC; --theme-rule: #CCCCCC;"))
        #expect(css.contains("main del, main s { text-decoration-line: line-through; }"))
        #expect(
            css.contains("main .task-list-item-checkbox:checked { accent-color: #111111; width: 15px; height: 15px; }"))
        #expect(css.contains("main figcaption {"))
        let dark = CSSThemeProjector.stylesheet(for: try ResolvedTheme(makeRichTheme()), mode: .dark)
        #expect(dark.contains("--theme-palette-1: #88BBFF;"))
    }

    @Test func typstStylesRichContent() throws {
        let module = TypstThemeProjector.module(for: try ResolvedTheme(makeRichTheme())).source
        #expect(module.contains("palette: (rgb(\"#0055AA\"), rgb(\"#AA5500\"), rgb(\"#00AA55\")),"))
        #expect(module.contains("palette: (rgb(\"#88BBFF\"), rgb(\"#FFBB88\"), rgb(\"#88FFBB\")),"))
        #expect(module.contains("show raw.where(block: false): set text(font: (\"JetBrains Mono\", "))
        #expect(module.contains("size: 9.75pt"))
        #expect(module.contains("show raw.where(block: false): it => box(fill: c.inline-code-fill"))
        #expect(module.contains("show line.where(length: 100%): set line(stroke: 0.5pt + c.thematic-break)"))
        #expect(module.contains("set table(stroke: 0.5pt + c.table)"))
        #expect(module.contains("show math.equation.where(block: true): set text(font: (\"STIX Two Math\""))
        #expect(module.contains("fill: c.math-display)"))
        #expect(module.contains("show figure.where(kind: \"md-diagram\"): set block(above: 18pt, below: 12pt)"))
        #expect(module.contains("show figure.caption: set text("))
    }

    @Test func everyViewSeesTheSameValues() throws {
        // One resolved value, three projections: the size of inline code
        // (13 px), the display-math ink and the first series color.
        let resolved = try ResolvedTheme(makeRichTheme())
        let css = CSSThemeProjector.stylesheet(for: resolved, mode: .light)
        let typst = TypstThemeProjector.module(for: resolved).source
        let ink = try #require(resolved.light.style(for: .displayMath).foreground)
        #expect(css.contains("color: \(ink.hex);"))
        #expect(typst.contains("math-display: rgb(\"\(ink.hex)\")"))
        let size = try #require(resolved.light.style(for: .inlineCode).size)
        #expect(css.contains("font-size: \(Int(size.value))px;"))
        #expect(typst.contains("size: \(size.points)pt"))
        let first = try #require(resolved.light.palette.first)
        #expect(css.contains("--theme-palette-1: \(first.hex);"))
        #expect(typst.contains("palette: (rgb(\"\(first.hex)\")"))
    }

    @Test func alertsHaveTheirColorsInEveryView() throws {
        let resolved = try ResolvedTheme(makeRichTheme())
        #expect(resolved.light.style(for: .alertWarning).foreground?.hex == "#9A6700")
        #expect(resolved.dark.style(for: .alertNote).foreground?.hex == "#4493F8")
        #expect(DocumentStyleRole.alertCaution.alertKind == "caution")
        let css = CSSThemeProjector.stylesheet(for: resolved, mode: .light)
        #expect(css.contains("main .markdown-alert-tip { border-inline-start-color: #1A7F37;"))
        #expect(css.contains("main .markdown-alert-tip .markdown-alert-title { color: #1A7F37; }"))
        let typst = TypstThemeProjector.module(for: resolved).source
        #expect(typst.contains("alert-important: rgb(\"#8250DF\")"))
    }

    @Test func emphasisStaysItalicInTypst() throws {
        // `emph` toggles italic: setting italic on it would make it upright.
        let typst = TypstThemeProjector.module(for: try ResolvedTheme(makeRichTheme())).source
        #expect(!typst.contains("show emph: set text(style: \"italic\")"))
        var upright = makeRichTheme()
        upright.styles.append(ThemeRoleStyle(role: .emphasis, text: SemanticTextOverrides(slant: .normal)))
        let plain = TypstThemeProjector.module(for: try ResolvedTheme(upright)).source
        #expect(plain.contains("show emph: it => text(style: \"normal\", it.body)"))
    }

    @Test func libraryFindsADocumentsTheme() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = ThemeLibrary(root: folder)
        #expect(library.theme(named: "petrol")?.name == "Petrol")
        #expect(library.theme(named: "00000000-0000-4000-8000-000000000102")?.name == "Editorial Classic")
        #expect(library.theme(named: "  ") == nil)
        #expect(library.theme(named: nil) == nil)
        #expect(library.theme(named: "Nope") == nil)
    }
}

@Test func readerPresetsResolveAndProjectInBothModes() throws {
    #expect(BuiltinThemes.readerPresets.map(\.name) == ["System", "Editorial", "Technical", "Compact"])
    for theme in BuiltinThemes.readerPresets {
        #expect(theme.isBuiltin)
        #expect(BuiltinThemes.theme(theme.id) == theme)
        let resolved = try ResolvedTheme(theme)
        for mode in [ThemeMode.light, .dark] {
            #expect(!CSSThemeProjector.stylesheet(for: resolved, mode: mode).isEmpty)
        }
    }
    let editorial = try ResolvedTheme(BuiltinThemes.readerPresets[1])
    #expect(CSSThemeProjector.stylesheet(for: editorial, mode: .light).contains("#FAF7F0"))
    #expect(CSSThemeProjector.stylesheet(for: editorial, mode: .dark).contains("#262524"))
}

@Test func systemFontIsTheInterfaceFontInCSSAndFallsBackInTypst() throws {
    let system = try ResolvedTheme(BuiltinThemes.readerPresets[0])
    #expect(system.light.style(for: .body).font?.isSystem == true)
    let css = CSSThemeProjector.stylesheet(for: system, mode: .light)
    #expect(css.contains("font-family: system-ui, -apple-system, BlinkMacSystemFont, sans-serif;"))
    let module = TypstThemeProjector.module(for: system, options: TypstThemeOptions(availableFamilies: []))
    #expect(!module.source.contains("system-ui"))
    #expect(!module.missingFamilies.contains("system-ui"))
}

@Test func defaultSizesFollowTheBodySizeAndUnit() throws {
    // The reader presets set the body in rem and leave h4 to h6, captions
    // and task markers to the defaults.
    let system = try ResolvedTheme(BuiltinThemes.readerPresets[0])
    let light = system.light
    #expect(light.style(for: .body).size == ThemeLength(1, .rem))
    #expect(light.style(for: .h5).size == ThemeLength(1.235, .rem))
    #expect(light.style(for: .h6).size == ThemeLength(1, .rem))
    #expect(light.style(for: .figureCaption).size == ThemeLength(0.824, .rem))
    #expect(light.style(for: .footnote).size == ThemeLength(0.824, .rem))
    #expect(light.style(for: .checkedMarker).size == ThemeLength(0.941, .rem))
    #expect(light.style(for: .inlineCode).size == ThemeLength(0.88, .rem))
    // A 17 px body keeps the 0.8 sizes.
    let petrol = try ResolvedTheme(#require(BuiltinThemes.all.first)).light
    #expect(petrol.style(for: .figureCaption).size == ThemeLength(14))
    #expect(petrol.style(for: .uncheckedMarker).size == ThemeLength(16))
}

@Test func imageRuleSelectsBlockImagesOnly() throws {
    let css = CSSThemeProjector.stylesheet(for: try ResolvedTheme(BuiltinThemes.readerPresets[0]), mode: .light)
    #expect(css.contains("main p > img:only-child:not(.math), main figure img:not(.math) {"))
    #expect(!css.contains("main img {"))
}
