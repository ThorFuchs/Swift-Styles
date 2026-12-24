// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// Padding, borders and rounded corners of a role.
@Suite struct BoxStyleTests {
    static func theme(_ styles: [ThemeRoleStyle]) -> StyleTheme {
        StyleTheme(
            name: "Boxes", fonts: [ThemeFont(id: "font/a", label: "A", family: "AAA", fallback: .serif)],
            colors: [
                ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#000000"),
                ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
                ThemeColor(id: "color/bar", label: "Bar", light: "#0B6E75", dark: "#5CC8CF"),
            ],
            surfaces: [ThemeSurface(id: "surface/a", label: "A", light: "#F0F0F0", dark: "#101010")],
            scales: [
                ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
                ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 4),
                ThemeScale(id: "scale/pad", label: "Pad", kind: .spacing, value: 1, unit: .rem),
            ],
            styles: [
                ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ] + styles)
    }

    static let bar = StyleBorderBinding.line(width: "scale/line", color: "color/bar", style: .solid)

    static func css(_ theme: StyleTheme, _ mode: ThemeMode = .light) throws -> String {
        try CSSThemeProjector.stylesheet(for: ResolvedTheme(theme), mode: mode)
    }

    static func typst(_ theme: StyleTheme) throws -> String {
        try TypstThemeProjector.module(for: ResolvedTheme(theme)).source
    }

    @Test func aBoxNeedsFormat5AndSurvivesStorage() throws {
        let plain = Self.theme([ThemeRoleStyle(role: .quote, surfaceRef: "surface/a")])
        #expect(plain.formatVersion == 4)
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("\"box\""))

        let boxed = Self.theme([ThemeRoleStyle(
            role: .quote, box: .init(paddingBlock: .zero, paddingInline: .token("scale/pad"), borderStart: Self.bar))])
        #expect(boxed.formatVersion == 5)
        #expect(try JSONDecoder().decode(StyleTheme.self, from: JSONEncoder().encode(boxed)) == boxed)
        var old = boxed
        old.formatVersion = 4
        #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }
    }

    @Test func rolesWithoutABoxAndBadReferencesAreRefused() throws {
        #expect(throws: StyleThemeError.invalidRole("paragraph")) {
            try Self.theme([ThemeRoleStyle(role: .paragraph, box: .init(radius: .zero))]).validated()
        }
        #expect(throws: StyleThemeError.invalidRole("table.body-cell")) {
            try Self.theme([ThemeRoleStyle(role: .tableBodyCell, box: .init(borderTop: Self.bar))]).validated()
        }
        for (box, missing) in [
            (SemanticBoxBindings(paddingBlock: .token("scale/body")), "scale/body"),
            (.init(radius: .token("scale/none")), "scale/none"),
            (.init(borderEnd: .line(width: "scale/body", color: "color/bar", style: .solid)), "scale/body"),
            (.init(borderEnd: .line(width: "scale/line", color: "color/none", style: .solid)), "color/none"),
        ] {
            #expect(throws: StyleThemeError.missingReference(missing)) {
                try Self.theme([ThemeRoleStyle(role: .quote, box: box)]).validated()
            }
        }
    }

    @Test func aQuoteDrawsItsOwnBar() throws {
        let theme = Self.theme([ThemeRoleStyle(
            role: .quote,
            box: .init(paddingBlock: .zero, paddingInline: .token("scale/pad"), borderStart: Self.bar, radius: .zero))])
        let css = try Self.css(theme)
        #expect(css.contains(
            "main blockquote { padding-block: 0px; padding-inline: 1rem; border-inline-start: 4px solid #0B6E75; "
                + "border-radius: 0px; }"))
        #expect(!css.contains("blockquote { border-inline-start-color"), "the accent must not recolor the theme's own bar")
        #expect(try Self.css(theme, .dark).contains("border-inline-start: 4px solid #5CC8CF;"))

        let typst = try Self.typst(theme)
        #expect(typst.contains(
            "show quote.where(block: true): it => block(width: 100%, inset: (x: 12pt - 1em, y: 0pt), "
                + "stroke: (left: 3pt + c.blockquote-border-left), radius: 0pt, it)"))
        #expect(typst.contains("blockquote-border-left: rgb(\"#0B6E75\")"))
        #expect(typst.contains("blockquote-border-left: rgb(\"#5CC8CF\")"))
    }

    @Test func dashedLinesAndRemovedBordersReachBothTargets() throws {
        let dashed = StyleBorderBinding.line(width: "scale/line", color: "color/bar", style: .dashed)
        let theme = Self.theme([
            ThemeRoleStyle(role: .code, surfaceRef: "surface/a", box: .init(borderTop: dashed, borderStart: .zero)),
        ])
        #expect(try Self.css(theme).contains("border-block-start: 4px dashed #0B6E75; border-inline-start: 0; }"))
        // The padding and the corners stay the module's own.
        #expect(try Self.typst(theme).contains(
            "block(fill: c.code-block-fill, inset: 8pt, stroke: (top: (paint: c.code-block-border-top, thickness: 3pt, "
                + "dash: \"dashed\")), radius: 3pt, width: 100%, it)"))
    }

    @Test func paddingAloneAddsNoOtherSpaceInTypst() throws {
        let theme = Self.theme([ThemeRoleStyle(role: .code, box: .init(paddingInline: .token("scale/pad")))])
        #expect(try Self.typst(theme).contains("it => block(inset: (x: 12pt, y: 0pt), width: 100%, it)"))
    }

    @Test func tableCellsTakePadding() throws {
        let theme = Self.theme([ThemeRoleStyle(role: .tableHeader, box: .init(paddingBlock: .token("scale/pad")))])
        #expect(try Self.css(theme).contains("main th { padding-block: 1rem; }"))
        #expect(try Self.typst(theme).contains(
            "inset: (_, y) => if y == 0 { (x: 5pt, y: 12pt) } else { (x: 5pt, y: 5pt) }"))
    }

    @Test func alertsKeepTheirBarColorUnlessTheThemeDrawsTheBar() throws {
        let theme = Self.theme([ThemeRoleStyle(role: .alertTip, box: .init(borderStart: Self.bar))])
        let rule = try #require(Self.css(theme).split(separator: "\n").first { $0.hasPrefix("main .markdown-alert-tip {") })
        #expect(rule.hasSuffix("border-inline-start: 4px solid #0B6E75; }"), "the theme's own bar comes last: \(rule)")
        #expect(try ResolvedTheme(theme).losses(in: .typst).isEmpty)
        #expect(try Self.typst(theme).contains(
            "alert-tip: (block: (stroke: (left: 3pt + c.alert-tip-border-left)"))
    }

    @Test func aDocumentChangesOneSide() throws {
        let theme = Self.theme([ThemeRoleStyle(role: .quote, box: .init(padding: .token("scale/pad"), border: Self.bar))])
        let changes = DocumentStyleOverrides(styles: ["blockquote": .init(box: .init(borderTop: .zero, radius: .zero))])
        let box = try #require(theme.applying(changes).style(for: .quote)?.box)
        #expect(box.borderTop == .zero && box.radius == .zero)
        #expect(box.borderEnd == Self.bar && box.paddingBlock == .token("scale/pad"))
        #expect(try Self.theme([]).applying(changes).formatVersion == 5)
    }

    @Test func anEmptyBoxIsDroppedWhenEditing() throws {
        var theme = Self.theme([])
        try theme.updateStyle(.quote) { $0.box = .init() }
        #expect(theme.style(for: .quote)?.box == nil && theme.formatVersion == 4)
        try theme.updateStyle(.quote) { $0.box = .init(radius: .token("scale/line")) }
        #expect(theme.formatVersion == 5)
    }
}
