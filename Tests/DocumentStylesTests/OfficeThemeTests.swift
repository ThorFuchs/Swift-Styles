// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif
import Testing

@testable import DocumentStyles

/// The styles for Word and OpenDocument. ``ThemeTargetSupportTests`` checks that each property arrives.
@Suite struct OfficeThemeTests {
    static func theme(_ styles: [ThemeRoleStyle], family: String = "AAA") throws -> ResolvedTheme {
        try ResolvedTheme(
            StyleTheme(
                name: "Office",
                fonts: [ThemeFont(id: "font/a", label: "A", family: family, fallback: .serif)],
                colors: [
                    ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#101010"),
                    ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
                    ThemeColor(id: "color/line", label: "Line", light: "#AA0000", dark: "#FF8888"),
                ],
                surfaces: [
                    ThemeSurface(id: "surface/a", label: "A", light: "#DDEEFF", dark: "#223344"),
                    ThemeSurface(
                        id: "surface/b", label: "B", light: "#FF0000", lightSecondary: "#FFFF01", dark: "#000000",
                        darkSecondary: "#202020"),
                ],
                scales: [
                    ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
                    ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 40),
                    ThemeScale(id: "scale/pad", label: "Padding", kind: .spacing, value: 60),
                ],
                styles: [
                    ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                    ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body"),
                ] + styles))
    }

    /// The XML of a style with an ID.
    static func style(_ id: String, in xml: String) throws -> String {
        let start = try #require(
            xml.range(of: "w:styleId=\"\(id)\">") ?? xml.range(of: "<style:style style:name=\"\(id)\""), "\(id)")
        let rest = xml[start.lowerBound...]
        return String(rest[..<(try #require(rest.range(of: "</w:style>") ?? rest.range(of: "</style:style>")).lowerBound)])
    }

    @Test func thePartsAreWellFormed() throws {
        let theme = try Self.theme([], family: "A & B")
        let word = DOCXThemeProjector.parts(for: theme)
        let text = ODTThemeProjector.parts(for: theme)
        for xml in [word.styles, "<a xmlns:style=\"s\" xmlns:fo=\"f\" xmlns:text=\"t\" xmlns:table=\"b\">\(text.styles)\(text.tableStyles)</a>"] {
            #expect(XMLParser(data: Data(xml.utf8)).parse())
            #expect(xml.contains("A &amp; B"))
        }
        #expect(word.families.first == "A & B")
    }

    @Test func everyStyleOfTheDocumentationExists() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Docs/OfficeElements.md")
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let word = DOCXThemeProjector.parts(for: try Self.theme([])).styles
        let parts = ODTThemeProjector.parts(for: try Self.theme([]))
        let text = parts.styles + parts.tableStyles
        var count = 0
        for line in lines where line.hasPrefix("| `") {
            let cells = line.components(separatedBy: "|")
            for id in cells[1].components(separatedBy: "`").enumerated().filter({ $0.offset % 2 == 1 }).map(\.element) {
                count += 1
                let isWord = !cells[3].contains("OpenDocument only")
                let isText = !cells[3].contains("Word only")
                #expect(word.contains("w:styleId=\"\(id)\"") == isWord, "\(id)")
                #expect(text.contains("style:name=\"\(id)\"") == isText, "\(id)")
            }
        }
        #expect(count > 40)
    }

    @Test func wordHasAStyleForEverySetOfInlineRoles() throws {
        let word = DOCXThemeProjector.parts(
            for: try Self.theme([
                ThemeRoleStyle(role: .strong, foregroundRef: "color/line"),
                ThemeRoleStyle(role: .inlineCode, foregroundRef: "color/ink", surfaceRef: "surface/a"),
            ]))
        let both = try Self.style("StrongEmphasisInlineCode", in: word.styles)
        #expect(both.contains("<w:semiHidden/>"))
        #expect(both.contains("<w:b/>") && both.contains("<w:i/>") && both.contains("DDEEFF"))
        // The later role wins, as the inner element does in HTML.
        #expect(both.contains("<w:color w:val=\"111111\"/>"))
        #expect(word.styles.components(separatedBy: "w:type=\"character\"").count - 1 == 31 + 9)
        // Word would turn bold off in a bold paragraph if only the style said so.
        #expect(word.directProperties["StrongEmphasis"] == "<w:b/><w:bCs/><w:i/><w:iCs/>")
        #expect(word.directProperties["Strikethrough"] == nil)
    }

    @Test func listsInABoxHangByTheWholeIndent() throws {
        let parts = ODTThemeProjector.parts(for: try Self.theme([]))
        let list = try #require(
            parts.styles.components(separatedBy: "<text:list-style style:name=\"BoxNumberDot\">").dropFirst().first?
                .components(separatedBy: "</text:list-level-style-number>").first)
        let indent = parts.layout.orderedList.indent
        #expect(parts.layout.orderedList.hanging < indent)
        #expect(list.contains("text:label-followed-by=\"nothing\""))
        #expect(list.contains("fo:text-indent=\"-\(Int(indent))pt\" fo:margin-left=\"\(Int(indent))pt\""), "\(list)")
    }

    @Test func formulasInOpenDocumentTakeColorAndSize() throws {
        let parts = ODTThemeProjector.parts(
            for: try Self.theme([ThemeRoleStyle(role: .displayMath, foregroundRef: "color/line")]))
        #expect(parts.mathProperties["DisplayMath"]?.contains(" mathcolor=\"#AA0000\" mathsize=\"") == true)
        #expect(parts.mathProperties["InlineMath"]?.contains("#AA0000") == false)
    }

    @Test func boxesStayInWhatWordCanDraw() throws {
        let theme = try Self.theme([
            ThemeRoleStyle(
                role: .quote,
                box: .init(
                    paddingInline: .token("scale/pad"),
                    borderStart: .line(width: "scale/line", color: "color/line", style: .dashed)))
        ])
        // 40 px are 30 points and 60 px are 45. Word draws 12 and 31 at most.
        let word = DOCXThemeProjector.parts(for: theme)
        let quote = try Self.style("Quote", in: word.styles)
        #expect(quote.contains("<w:left w:val=\"dashed\" w:sz=\"96\" w:space=\"31\" w:color=\"AA0000\"/>"))
        #expect(quote.contains("<w:ind w:left=\"860\""))
        #expect(word.layout.boxes["Quote"]?.indent == 43)
        let text = ODTThemeProjector.parts(for: theme)
        #expect(try Self.style("Quote", in: text.styles).contains("fo:border-left=\"30pt dashed #AA0000\" fo:padding-left=\"45pt\""))
        #expect(text.layout.boxes["Quote"]?.indent == 75)
    }

    @Test func aGradientBecomesItsMiddle() throws {
        let theme = try Self.theme([ThemeRoleStyle(role: .code, surfaceRef: "surface/b")])
        #expect(try Self.style("Code", in: DOCXThemeProjector.parts(for: theme).styles).contains("w:fill=\"FF7F00\""))
        #expect(
            try Self.style("Code", in: ODTThemeProjector.parts(for: theme).styles).contains("fo:background-color=\"#FF7F00\""))
    }

    @Test func thePaperIsWrittenUnlessItIsWhite() throws {
        let theme = try Self.theme([])
        #expect(DOCXThemeProjector.parts(for: theme).background.isEmpty)
        #expect(ODTThemeProjector.parts(for: theme).pageProperties.isEmpty)
        #expect(DOCXThemeProjector.parts(for: theme, mode: .dark).background == "<w:background w:color=\"101010\"/>")
        #expect(ODTThemeProjector.parts(for: theme, mode: .dark).pageProperties.contains("#101010"))
    }

    @Test func listsKeepTheirMarkersBesideOrInTheText() throws {
        let inside = try Self.theme([
            ThemeRoleStyle(role: .orderedList, layout: .init(markerPosition: .inside)),
            ThemeRoleStyle(role: .orderedMarker, marker: .decimalLeadingZero),
        ])
        let word = DOCXThemeProjector.parts(for: inside)
        #expect(word.orderedList.format == "decimalZero" && word.orderedList.text == "%1")
        #expect(word.orderedList.suffix == "space" && word.orderedList.justification == "left")
        #expect(word.unorderedList.suffix == "tab" && word.unorderedList.justification == "right")
        #expect(word.layout.orderedList.hanging == 0 && word.layout.unorderedList.hanging > 0)
    }
}
