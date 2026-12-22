// Adapted from Swift-DocStudio with generic examples and terminology.
import DocumentStyles
import Foundation
import Testing

/// A small valid theme with a format-3 role.
private func makeTheme() -> StyleTheme {
    StyleTheme(
        name: "Test",
        fonts: [
            ThemeFont(id: "font/body", label: "Body", family: "Literata", fallback: .serif),
            ThemeFont(id: "font/code", label: "Code", family: "JetBrains Mono", fallback: .monospace),
        ],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#ffffff", dark: "#101010"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
            ThemeColor(id: "color/accent", label: "Accent", light: "#0055AA", dark: "#88BBFF"),
            ThemeColor(id: "color/heading", label: "Heading", alias: "color/accent"),
        ],
        surfaces: [ThemeSurface(id: "surface/code", label: "Code", light: "#F0F0F0", dark: "#202020")],
        scales: [
            ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
            ThemeScale(id: "scale/h1", label: "H1", kind: .typeSize, value: 2, unit: .rem),
            ThemeScale(id: "scale/gap", label: "Gap", kind: .spacing, value: 12),
            ThemeScale(id: "scale/leading", label: "Leading", kind: .leading, value: 1.6),
        ],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ThemeRoleStyle(
                role: .h1, foregroundRef: "color/heading", sizeRef: "scale/h1",
                layout: SemanticLayoutBindings(before: .token("scale/gap"), after: .zero)),
            ThemeRoleStyle(role: .code, fontRef: "font/code", surfaceRef: "surface/code"),
            ThemeRoleStyle(
                role: .paragraph, layout: SemanticLayoutBindings(alignment: .justify, after: .token("scale/gap"))),
            ThemeRoleStyle(role: .orderedMarker, foregroundRef: "color/accent", marker: .lowerRoman),
        ])
}

@Suite("Theme model")
struct ThemeModelTests {
    @Test func builtinThemesAreValidAndResolve() throws {
        #expect(BuiltinThemes.all.count == 6)
        for theme in BuiltinThemes.all {
            let resolved = try ResolvedTheme(theme)
            #expect(resolved.light.styles.count == DocumentStyleRole.allCases.count)
            #expect(theme.isBuiltin)
        }
        #expect(BuiltinThemes.theme(UUID(uuidString: "00000000-0000-4000-8000-000000000101")!)?.name == "Petrol")
    }

    @Test func validationNormalizesColors() throws {
        let theme = try makeTheme().validated()
        #expect(theme.colors[0].light == "#FFFFFF")
        #expect(theme.color("color/heading", mode: .dark) == "#88BBFF")
    }

    @Test func rejectsBrokenThemes() {
        var missing = makeTheme()
        missing.styles[2].sizeRef = "scale/nope"
        #expect(throws: StyleThemeError.missingReference("scale/nope")) { try missing.validated() }

        var cycle = makeTheme()
        cycle.colors[2] = ThemeColor(id: "color/accent", label: "Accent", alias: "color/heading")
        #expect(throws: StyleThemeError.self) { try cycle.validated() }

        var duplicate = makeTheme()
        duplicate.fonts.append(duplicate.fonts[0])
        #expect(throws: StyleThemeError.duplicateResource("font/body")) { try duplicate.validated() }

        var wrongKind = makeTheme()
        wrongKind.styles[1].sizeRef = "scale/gap"
        #expect(throws: StyleThemeError.missingReference("scale/gap")) { try wrongKind.validated() }

        var surfaceOnBody = makeTheme()
        surfaceOnBody.styles[1].surfaceRef = "surface/code"
        #expect(throws: StyleThemeError.self) { try surfaceOnBody.validated() }

        var badColor = makeTheme()
        badColor.colors[0].light = "white"
        #expect(throws: StyleThemeError.invalidColor("white")) { try badColor.validated() }

        var quote = makeTheme()
        quote.fonts[0].family = "Evil\"Font"
        #expect(throws: StyleThemeError.invalidResource("font/body")) { try quote.validated() }

        var oldFormat = makeTheme()
        oldFormat.formatVersion = 1
        #expect(throws: StyleThemeError.self) { try oldFormat.validated() }
    }

    @Test func resolvesDefaultsAndReferences() throws {
        let resolved = try ResolvedTheme(makeTheme())
        let light = resolved.light
        #expect(light.paper.hex == "#FFFFFF")
        #expect(light.leading == 1.6)
        #expect(light.style(for: .h1).foreground?.hex == "#0055AA")
        #expect(light.style(for: .h1).size == ThemeLength(2, .rem))
        #expect(light.style(for: .h1).text.weight == .bold)
        #expect(light.style(for: .h1).layout.after == ThemeLength(0))
        #expect(light.style(for: .h2).size == ThemeLength(23.5))  // 25 px at a 17 px body, here 16 px
        #expect(light.style(for: .link).foreground?.hex == "#0055AA")
        #expect(light.style(for: .link).text.decoration == .underline)
        #expect(light.style(for: .strong).text.weight == .bolder)
        #expect(light.style(for: .code).surface == .solid(ThemeColorValue(rgb: 0xF0F0F0)))
        #expect(light.style(for: .paragraph).layout.after == ThemeLength(12))
        #expect(light.style(for: .orderedMarker).marker == .lowerRoman)
        #expect(resolved.dark.style(for: .h1).foreground?.hex == "#88BBFF")
        #expect(ThemeLength(16).points == 12)
        #expect(ThemeLength(1, .rem).points == 12)
    }

    @Test func reportsLowContrast() throws {
        var theme = makeTheme()
        theme.colors[2].light = "#F5F5F5"
        let resolved = try ResolvedTheme(theme)
        #expect(resolved.diagnostics.contains { $0.issue == .lowContrast && $0.role == .h1 && $0.mode == .light })
        #expect(!resolved.diagnostics.contains { $0.issue == .lowContrast && $0.mode == .dark })
    }

    @Test func jsonRoundTripsAndReadsExtendedThemes() throws {
        let theme = try makeTheme().validated()
        #expect(try StyleTheme.decode(theme.jsonData()) == theme)

        // An extended theme carries pins and native surface appearances; they
        // are left out.
        let extendedTheme = """
            {"formatVersion":2,"id":"8E1B7D2C-7F2A-4C55-9D57-3D0F0C9E0A11","revision":3,"origin":"personal",
             "name":"Mine","summary":"","category":"Personal",
             "fonts":[{"id":"font/body","label":"Body","family":"Literata","fallback":"serif",
               "pin":{"library":"FontStudio","assetID":"x","revision":1,"digest":"\(String(repeating: "a", count: 64))"}}],
             "colors":[{"id":"color/paper","label":"Paper","light":"#FFFFFF","dark":"#000000"},
               {"id":"color/ink","label":"Ink","light":"#000000","dark":"#FFFFFF"}],
             "surfaces":[{"id":"surface/code","label":"Code","light":"#EEEEEE","lightSecondary":"#DDDDDD",
               "dark":"#111111","darkSecondary":"#222222","lightAppearance":{"anything":1}}],
             "scales":[{"id":"scale/body","label":"Body","kind":"Type Size","value":1.0625,"sourceUnit":"rem"}],
             "styles":[{"role":"document.paper","foregroundRef":"color/paper"},
               {"role":"body","fontRef":"font/body","foregroundRef":"color/ink","sizeRef":"scale/body"},
               {"role":"code-block","surfaceRef":"surface/code"}]}
            """
        let read = try StyleTheme.decode(Data(extendedTheme.utf8))
        #expect(read.name == "Mine")
        #expect(read.scales[0].unit == .rem)
        let resolved = try ResolvedTheme(read)
        #expect(
            resolved.light.style(for: .code).surface
                == .linear(ThemeColorValue(rgb: 0xEEEEEE), ThemeColorValue(rgb: 0xDDDDDD), degrees: 0))
    }

    @Test func customizedCopyRemembersItsOrigin() {
        let builtin = BuiltinThemes.all[0]
        let copy = builtin.customizedCopy()
        #expect(copy.name == "Petrol Copy")
        #expect(copy.origin == .personal)
        #expect(copy.revision == 0)
        #expect(copy.basedOn == ThemeBasedOn(id: builtin.id, revision: 1))
        #expect(copy.id != builtin.id)
    }
}

@Suite("Theme library")
struct ThemeLibraryTests {
    private func makeLibrary() -> ThemeLibrary {
        ThemeLibrary(
            root: FileManager.default.temporaryDirectory.appendingPathComponent("themes-\(UUID().uuidString)"))
    }

    @Test func savesListsAndRemovesPersonalThemes() throws {
        let library = makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        #expect(library.allThemes().count == 6)

        let saved = try library.save(makeTheme())
        #expect(saved.revision == 1)
        let again = try library.save(saved)
        #expect(again.revision == 2)
        #expect(library.personalThemes() == [again])
        #expect(library.theme(saved.id) == again)
        #expect(library.allThemes().count == 7)

        try library.remove(saved.id)
        #expect(library.personalThemes().isEmpty)
    }

    @Test func neverWritesBuiltinThemes() {
        let library = makeLibrary()
        #expect(throws: StyleThemeError.invalidIdentity) { try library.save(BuiltinThemes.all[0]) }
    }

    @Test func importsCopiesOfKnownThemes() throws {
        let library = makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("petrol-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try BuiltinThemes.all[0].jsonData().write(to: file)

        let imported = try library.importTheme(at: file)
        #expect(imported.origin == .personal)
        #expect(imported.id != BuiltinThemes.all[0].id)
        #expect(imported.name == "Petrol")
        let second = try library.importTheme(at: file)
        #expect(second.id != imported.id)
        #expect(library.personalThemes().count == 2)
    }
}

@Suite("Projectors")
struct ProjectorTests {
    @Test func typstModuleStylesRolesAndBothModes() throws {
        let module = TypstThemeProjector.module(for: try ResolvedTheme(makeTheme()))
        let source = module.source
        #expect(source.contains("#let theme(mode: \"light\", body) = {"))
        #expect(source.contains("light: ("))
        #expect(source.contains("dark: ("))
        #expect(source.contains("paper: rgb(\"#101010\"),"))
        #expect(source.contains("set page(fill: c.paper)"))
        #expect(source.contains("set text(font: (\"Literata\", \"Libertinus Serif\"), size: 12pt, fill: c.body)"))
        #expect(source.contains("set par(leading: 0.9em, spacing: 0.9em + 9pt, justify: true)"))
        #expect(
            source.contains(
                "show heading.where(level: 1): set text(size: 24pt, weight: \"bold\", fill: c.heading-1)"))
        #expect(source.contains("show heading.where(level: 1): set block(above: 9pt, below: 0pt)"))
        #expect(source.contains("show link: underline"))
        #expect(source.contains("show raw: set text(font: (\"JetBrains Mono\", \"DejaVu Sans Mono\"))"))
        #expect(source.contains("show raw.where(block: true): it => block(fill: c.code-block-fill"))
        #expect(source.contains("numbering: n => text(fill: c.list-marker-ordered)[#numbering(\"i.\", n)]"))
        #expect(source.hasSuffix("  body\n}\n"))
        #expect(module.missingFamilies.isEmpty)
    }

    @Test func typstModuleLeavesOutMissingFamilies() throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        let module = TypstThemeProjector.module(for: theme, options: TypstThemeOptions(availableFamilies: ["menlo"]))
        #expect(module.missingFamilies == ["Georgia", "Helvetica Neue"])
        #expect(!module.source.contains("Georgia"))
        #expect(module.source.contains("(\"Menlo\", \"DejaVu Sans Mono\")"))
        #expect(module.families.contains("Libertinus Serif"))
        #expect(module.diagnostics.contains { $0.issue == .fontFallback && $0.role == .body })
        #expect(
            module.source.contains("quote-fill: gradient.linear(rgb(\"#F0F5EB\"), rgb(\"#D7E6DD\"), angle: 0deg)")
                || module.source.contains(
                    "blockquote-fill: gradient.linear(rgb(\"#F0F5EB\"), rgb(\"#D7E6DD\"), angle: 0deg)")
        )
        #expect(
            TypstThemeProjector.importLines(mode: .dark)
                == "#import \"theme.typ\": theme\n#show: theme.with(mode: \"dark\")\n")
    }

    @Test func cssStylesheetUsesScopeAndMode() throws {
        let theme = try ResolvedTheme(makeTheme())
        let css = CSSThemeProjector.stylesheet(for: theme, mode: .dark, scope: "article")
        #expect(css.contains("color-scheme: dark;"))
        #expect(css.contains("background-color: #101010;"))
        #expect(css.contains("article { max-width: 720px; line-height: 1.6; font-family: 'Literata', serif;"))
        #expect(css.contains("article h1 { font-size: 2rem; font-weight: 700; color: #88BBFF;"))
        #expect(css.contains("article pre { font-family: 'JetBrains Mono', monospace; background: #202020;"))
        #expect(css.contains("article ol > li { list-style-type: lower-roman; list-style-position: outside; }"))
    }

    /// Writes the module of every built-in theme and the test theme to
    /// `THEME_TYPST_OUTPUT`, to compile them with Typst outside the tests.
    @Test func writesModulesForTypstWhenAsked() throws {
        guard let folder = ProcessInfo.processInfo.environment["THEME_TYPST_OUTPUT"] else { return }
        let root = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (index, theme) in (BuiltinThemes.all + [makeTheme()]).enumerated() {
            let module = TypstThemeProjector.module(for: try ResolvedTheme(theme))
            try module.source.write(
                to: root.appendingPathComponent("theme\(index).typ"), atomically: true, encoding: .utf8)
        }
    }
}
