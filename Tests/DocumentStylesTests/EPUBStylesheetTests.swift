// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// The style sheet for e-books: the reader owns the font size, the page and the color scheme.
@Suite struct EPUBStylesheetTests {
    static func parts(_ css: String) throws -> (light: String, dark: String) {
        let query = "@media (prefers-color-scheme: dark) {\n"
        let parts = css.components(separatedBy: query)
        try #require(parts.count == 2)
        return (parts[0], parts[1])
    }

    /// The property names of each selector.
    static func properties(_ css: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for line in css.split(separator: "\n") {
            let rule = line.split(separator: "{", maxSplits: 1)
            guard rule.count == 2 else { continue }
            result[String(rule[0]), default: []] += rule[1].split(separator: ";").compactMap {
                $0.split(separator: ":").first.map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }
        return result
    }

    @Test func lengthsFollowTheReadersFontSize() throws {
        let css = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme(.quote, .before))
        #expect(css.contains("\nbody { line-height: "))
        #expect(css.contains("font-size: 1rem;"))
        #expect(css.contains("margin-block-start: 2.313rem;"))
        #expect(!css.contains("px"))
        // The measure of the body is a property of the page.
        #expect(try !#require(Self.properties(css)["body "]).contains("max-width"))
    }

    @Test func onlyLinesKeepPixels() throws {
        let css = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme(.quote, .border))
        #expect(css.contains("border-block-end: 37px dashed #AB12CD;"))
        #expect(css.components(separatedBy: "px").count == 3)
    }

    @Test func aTaskShowsItsBoxWithoutABullet() throws {
        let theme = try ThemeTargetSupportTests.theme(.unorderedMarker, .markerKind)
        for css in [CSSThemeProjector.epubStylesheet(for: theme, scope: "main"), CSSThemeProjector.stylesheet(for: theme, mode: .light)] {
            #expect(css.contains("main ul > li { list-style-type: square;"))
            #expect(css.contains("main .contains-task-list > li.task-list-item { list-style-type: none; }"))
        }
    }

    @Test func figuresStayInsideThePage() throws {
        let css = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme(.diagram, .measure))
        #expect(css.contains("max-width: min(100%, 48.563rem);"))
    }

    @Test func theDarkPartHoldsWhatDiffers() throws {
        let css = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme(.code, .surface))
        let (light, dark) = try Self.parts(css)
        #expect(light.contains("background: #FEDCBA;"))
        #expect(dark.contains("background: #ABCDEF;"))
        #expect(dark.contains("color-scheme: dark;"))
        #expect(!dark.contains("body h1 "))
    }

    /// The dark part replaces rules of the light one, so it must not miss a property that light sets.
    @Test func bothModesSetTheSameProperties() throws {
        var themes = try (BuiltinThemes.all + BuiltinThemes.readerPresets).map { try ResolvedTheme($0) }
        for role in DocumentStyleRole.allCases {
            for property in DocumentStyleProperty.allCases where role.properties.contains(property) {
                themes.append(try ThemeTargetSupportTests.theme(role, property))
            }
        }
        for theme in themes {
            let modes = ThemeMode.allCases.map { Self.properties(CSSThemeProjector.stylesheet(for: theme, mode: $0)) }
            #expect(modes[0] == modes[1], "\(theme.name)")
        }
    }

    /// Everything the style sheet of a page carries reaches the book too, apart from the line length.
    @Test func theBookCarriesWhatThePageCarries() throws {
        let plain = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme())
        for role in DocumentStyleRole.allCases {
            for property in DocumentStyleProperty.allCases
            where ThemeTarget.css.support(for: property, of: role) == .applied {
                let css = CSSThemeProjector.epubStylesheet(for: try ThemeTargetSupportTests.theme(role, property))
                let expected = !(role == .body && property == .measure)
                #expect((css != plain) == expected, "\(role.rawValue).\(property.rawValue)")
            }
        }
    }
}
