// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// The roles for the title of a document and its table of contents.
@Suite struct TitleAndContentsRoleTests {
    static let roles: [DocumentStyleRole] = [
        .documentTitle, .documentSubtitle, .documentByline, .contentsTitle, .contentsEntry, .contentsChapter,
    ]
    static let set = [
        ThemeRoleStyle(role: .documentTitle, foregroundRef: "color/word", layout: .init(alignment: .center)),
        ThemeRoleStyle(role: .contentsTitle, foregroundRef: "color/word"),
        ThemeRoleStyle(role: .contentsEntry, text: .init(slant: .italic)),
    ]

    @Test func onlyThemesThatUseThemNeedFormat8() throws {
        #expect(DocumentStyleRole.allCases.filter(\.requiresFormat8) == Self.roles)
        for role in Self.roles {
            let theme = BoxStyleTests.theme([ThemeRoleStyle(role: role, text: .init(slant: .italic))])
            #expect(theme.formatVersion == 8)
            #expect(try StyleTheme.decode(theme.jsonData()) == theme)
            var old = theme
            old.formatVersion = 7
            #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }
        }
        #expect(BuiltinThemes.all.allSatisfy { $0.formatVersion < 8 })
    }

    @Test func theyFollowTheHeadingsAndTheText() throws {
        let light = try CodeTokenRoleTests.theme([
            ThemeRoleStyle(role: .h1, foregroundRef: "color/word"),
            ThemeRoleStyle(role: .contentsEntry, text: .init(slant: .italic)),
        ]).light
        let title = light.style(for: .documentTitle)
        let first = light.style(for: .h1)
        #expect(title.foreground == first.foreground)
        #expect(try #require(title.size?.points) > #require(first.size?.points))
        #expect(light.style(for: .contentsTitle).size == light.style(for: .h2).size)
        // A chapter is an entry in bold.
        #expect(light.style(for: .contentsChapter).text.slant == .italic)
        #expect(light.style(for: .contentsChapter).text.weight == .bold)
        #expect(light.style(for: .contentsEntry).text.weight != .bold)
    }

    @Test func documentsWithoutThemKeepTheirContents() throws {
        let theme = try CodeTokenRoleTests.theme([])
        #expect(!TypstThemeProjector.module(for: theme).source.contains("outline"))
        let latex = LaTeXThemeProjector.package(for: theme).source
        #expect(!latex.contains("\\titlecontents") && !latex.contains("\\renewcommand\\tableofcontents"))
        #expect(!latex.contains("\\renewcommand\\@maketitle") && latex.contains("\\newcommand\\doctitle"))
    }

    @Test func everyTargetHasThem() throws {
        let theme = try CodeTokenRoleTests.theme(Self.set)
        let css = CSSThemeProjector.stylesheet(for: theme, mode: .light)
        #expect(css.contains(".document-title {") && css.contains(".contents-title {") && css.contains("a.contents-entry {"))
        let typst = TypstThemeProjector.module(for: theme).source
        #expect(typst.contains("document-title: (") && typst.contains("show outline.entry.where(level: 1): set text("))
        let latex = LaTeXThemeProjector.package(for: theme).source
        #expect(latex.contains("\\renewcommand\\@maketitle") && latex.contains("\\titlecontents{section}"))
        let chapters = LaTeXThemeProjector.package(for: theme, firstHeading: .chapter).source
        #expect(chapters.contains("\\titlecontents{chapter}") && !chapters.contains("\\titlecontents{subsubparagraph}"))
        let word = DOCXThemeProjector.parts(for: theme).styles
        let text = ODTThemeProjector.parts(for: theme).styles
        for style in ["Title", "Subtitle", "Byline", "TOCHeading"] + (1...6).map({ "TOC\($0)" }) {
            #expect(word.contains("w:styleId=\"\(style)\"") && text.contains("style:name=\"\(style)\""))
        }
    }

    @Test func eachLevelOfTheContentsMovesByTheIndent() throws {
        let styles = OfficeTheme(theme: try CodeTokenRoleTests.theme([]), mode: .light).paragraphs()
        let indents = (1...6).map { level in styles.first { $0.id == "TOC\(level)" }?.indent }
        #expect(indents == [0, 12, 24, 36, 48, 60])
    }
}
