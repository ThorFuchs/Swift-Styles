// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// The roles for keywords, strings and the other words of a code block.
@Suite struct CodeTokenRoleTests {
    static let tokens = DocumentStyleRole.allCases.filter(\.isCodeToken)

    static func theme(_ styles: [ThemeRoleStyle]) throws -> ResolvedTheme {
        try ResolvedTheme(
            StyleTheme(
                name: "Code",
                fonts: [ThemeFont(id: "font/a", label: "A", family: "A", fallback: .serif)],
                colors: [
                    ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#101010"),
                    ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
                    ThemeColor(id: "color/word", label: "Word", light: "#A00060", dark: "#FF90D0"),
                ],
                surfaces: [ThemeSurface(id: "surface/code", label: "Code", light: "#803050", dark: "#101010")],
                scales: [ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16)],
                styles: [
                    ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                    ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body"),
                ] + styles))
    }

    @Test func theRolesAreWordsOfACodeBlock() {
        #expect(Self.tokens.compactMap(\.codeToken) == ["keyword", "string", "number", "comment", "name"])
        #expect(!DocumentStyleRole.code.isCodeToken && !DocumentStyleRole.inlineCode.isCodeToken)
        // Another font or size would move the columns.
        #expect(Self.tokens.allSatisfy { $0.properties == [.foreground, .weight, .slant] })
    }

    @Test func onlyThemesThatUseThemNeedFormat7() throws {
        let theme = BoxStyleTests.theme([ThemeRoleStyle(role: .codeComment, text: .init(slant: .italic))])
        #expect(theme.formatVersion == 7)
        #expect(try StyleTheme.decode(theme.jsonData()) == theme)
        var old = theme
        old.formatVersion = 6
        #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }
        #expect(BuiltinThemes.all.allSatisfy { $0.formatVersion < 7 })
    }

    @Test func aThemeWithoutThemKeepsTheColorsOfTypst() throws {
        #expect(!TypstThemeProjector.module(for: try Self.theme([])).source.contains("set raw(theme"))
        #expect(!CSSThemeProjector.stylesheet(for: try Self.theme([]), mode: .light).contains("code-keyword"))
    }

    @Test func everyTargetHasTheWords() throws {
        let theme = try Self.theme([
            ThemeRoleStyle(role: .codeKeyword, foregroundRef: "color/word", text: .init(weight: .bold))
        ])
        #expect(
            CSSThemeProjector.stylesheet(for: theme, mode: .dark)
                .contains("main pre .code-keyword { font-weight: 700; color: #FF90D0; }"))
        let typst = TypstThemeProjector.module(for: theme).source
        #expect(typst.contains("+ c.code-keyword.to-hex() +") && typst.contains("<key>fontStyle</key><string>bold</string>"))
        #expect(
            LaTeXThemeProjector.package(for: theme).source
                .contains("\\newcommand\\doccodekeyword[1]{{\\bfseries\\color{doctheme-code-keyword}#1}}"))
        #expect(DOCXThemeProjector.parts(for: theme).directProperties["CodeKeyword"]?.contains("<w:b/>") == true)
        #expect(ODTThemeProjector.parts(for: theme).styles.contains("style:name=\"CodeKeyword\""))
    }

    @Test func theContrastIsThatOnTheCodeBlock() throws {
        func warns(_ styles: [ThemeRoleStyle]) throws -> Bool {
            try Self.theme(styles).diagnostics.contains { $0.role == .codeKeyword && $0.issue == .lowContrast }
        }
        let word = ThemeRoleStyle(role: .codeKeyword, foregroundRef: "color/word")
        #expect(try !warns([word]))
        #expect(try warns([word, ThemeRoleStyle(role: .code, surfaceRef: "surface/code")]))
    }
}
