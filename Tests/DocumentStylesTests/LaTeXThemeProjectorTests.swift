// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// What the LaTeX package says. `Scripts/check-latex-theme.sh` compiles it and looks at the pages.
@Suite struct LaTeXThemeProjectorTests {
    static func source(_ styles: [ThemeRoleStyle] = []) throws -> String {
        LaTeXThemeProjector.package(for: try ResolvedTheme(BoxStyleTests.theme(styles))).source
    }

    @Test func colorsHaveALightAndADarkValue() throws {
        let theme = try ResolvedTheme(BoxStyleTests.theme([ThemeRoleStyle(role: .h1, foregroundRef: "color/bar")]))
        let source = LaTeXThemeProjector.package(for: theme).source
        let light = try #require(theme.light.style(for: .h1).foreground).hex.dropFirst()
        let dark = try #require(theme.dark.style(for: .h1).foreground).hex.dropFirst()
        #expect(source.contains("\\doctheme@color{heading-1}{\(light)}{\(dark)}\n"))
        #expect(source.contains("\\color{doctheme-heading-1}"))
        #expect(LaTeXThemeProjector.importLines() == "\\usepackage{theme}\n")
        #expect(LaTeXThemeProjector.importLines(name: "x", mode: .dark) == "\\usepackage{x}\n\\docthemesetup{mode=dark}\n")
    }

    @Test func everyColorThatARuleNamesIsDefined() throws {
        for theme in BuiltinThemes.all {
            let source = LaTeXThemeProjector.package(for: try ResolvedTheme(theme)).source
            let defined = Set(source.matches(of: /\\doctheme@color\{([a-z0-9-]+)\}\{[0-9A-F]{6}\}\{[0-9A-F]{6}\}/).map(\.1))
            let named = Set(source.matches(of: /doctheme-((?!light-|dark-)[a-z][a-z0-9-]*)/).map(\.1))
            #expect(!named.isEmpty && named.isSubset(of: defined), "\(theme.name)")
        }
    }

    @Test func groupsAreClosed() throws {
        for theme in BuiltinThemes.all {
            for heading in [LaTeXPageProjector.FirstHeading.section, .chapter] {
                let source = LaTeXThemeProjector.package(for: try ResolvedTheme(theme), firstHeading: heading).source
                #expect(source.filter { $0 == "{" }.count == source.filter { $0 == "}" }.count)
                #expect(source.hasSuffix("\\endinput\n"))
            }
        }
    }

    @Test func theFirstLevelIsASectionOrAChapter() throws {
        let theme = try ResolvedTheme(BoxStyleTests.theme([]))
        let section = LaTeXThemeProjector.package(for: theme).source
        #expect(section.contains("\\titleformat{\\section}[hang]{\\doctheme@heading@i}"))
        #expect(section.contains("\\titleformat{\\subsubparagraph}[hang]{\\doctheme@heading@vi}"))
        let chapter = LaTeXThemeProjector.package(for: theme, firstHeading: .chapter).source
        #expect(chapter.contains("\\titleformat{\\chapter}[hang]{\\doctheme@heading@i}"))
        #expect(chapter.contains("\\titleformat{\\subparagraph}[hang]{\\doctheme@heading@vi}"))
        #expect(!chapter.contains("subsubparagraph"))
    }

    @Test func lengthsAreCSSPixels() throws {
        // The padding is 1 rem, 16 px.
        let source = try Self.source([
            ThemeRoleStyle(role: .code, surfaceRef: "surface/a", box: .init(paddingInline: .token("scale/pad")))
        ])
        #expect(source.contains("colback=doctheme-code-block-fill,left=12bp,right=12bp,"))
    }

    @Test func familiesKeepTheirName() throws {
        #expect(LaTeXPageProjector.fontName("A_B & C") == "A_B & C")
        #expect(LaTeXPageProjector.fontName("A\\input{x}%#\nB") == "AinputxB")
        let package = LaTeXThemeProjector.package(
            for: try ResolvedTheme(BoxStyleTests.theme([ThemeRoleStyle(role: .h1, fontRef: "font/a")])))
        #expect(package.families.contains("AAA"))
        #expect(package.source.contains("{AAA}{\\"))
    }

    @Test func aThemeNameStaysInItsComment() throws {
        var theme = BuiltinThemes.all[0]
        theme.name = "One\n\\input{x}"
        let source = LaTeXThemeProjector.package(for: try ResolvedTheme(theme)).source
        #expect(!source.split(separator: "\n").contains { !$0.hasPrefix("%") && $0.contains("\\input{x}") })
    }
}
