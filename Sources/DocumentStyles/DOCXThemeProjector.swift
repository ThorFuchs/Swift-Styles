// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A theme as the parts of a Word document (WordprocessingML).
///
/// The parts belong to a document that something else writes. The writer
///
/// 1. saves ``styles`` as `word/styles.xml`,
/// 2. puts ``background`` before `w:body` and ``settings`` first in
///    `w:settings`, unless the parts of a page style bring their own,
/// 3. gives paragraphs, characters and tables the style IDs in
///    `Docs/OfficeElements.md`,
/// 4. builds its lists from ``unorderedList`` and ``orderedList`` and takes
///    the distances that no style can hold from ``layout``.
public struct DOCXThemeParts: Equatable, Sendable {
    /// What a level of a list in `word/numbering.xml` says beside its number
    /// and its indent.
    public struct List: Equatable, Sendable {
        /// The value of `w:numFmt`.
        public let format: String
        /// The value of `w:lvlText`: a bullet, or `%1` for the number of the
        /// first level. The writer puts the period or parenthesis after it.
        public let text: String
        /// The value of `w:suff`: `tab`, or `space` for a marker in the line.
        public let suffix: String
        /// The value of `w:lvlJc`: `right` for a marker that ends before the
        /// text, or `left` for one in the line.
        public let justification: String
        /// The element `w:rPr` of the marker, or nothing.
        public let runProperties: String
    }

    /// The part `word/styles.xml`.
    public let styles: String
    /// The element `w:background`, for `w:document`, or nothing for white.
    public let background: String
    /// Elements for `w:settings`.
    public let settings: String
    public let unorderedList: List
    public let orderedList: List
    /// Elements for `w:rPr` that stand beside a character style, by its ID.
    ///
    /// Word turns bold off where a bold character style meets a bold
    /// paragraph style. Set on the text itself, it stays bold.
    public let directProperties: [String: String]
    /// Elements for `w:rPr` of the runs in a formula, by the ID `InlineMath`
    /// or `DisplayMath`. The runs of an equation have no style.
    public let mathProperties: [String: String]
    /// The value of `m:jc` for a formula of its own.
    public let mathAlignment: String
    public let layout: OfficeThemeLayout
    /// The families the styles name. Word replaces one that isn't installed.
    public let families: [String]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a theme into the styles of a Word document, for one mode: Word has
/// no light and dark version of a document.
public enum DOCXThemeProjector {
    /// The widest line and the largest distance to it that Word can draw, in points.
    static let widestLine = 12.0
    static let widestSpace = 31.0

    public static func parts(for theme: ResolvedTheme, mode: ThemeMode = .light) -> DOCXThemeParts {
        Writer(office: OfficeTheme(theme: theme, mode: mode)).write()
    }

    private struct Writer {
        let office: OfficeTheme

        func write() -> DOCXThemeParts {
            var direct: [String: String] = [:]
            for style in office.characters(combined: true) {
                let toggles = toggles(style.look)
                if !toggles.isEmpty { direct[style.id] = toggles }
            }
            var math: [String: String] = [:]
            for (id, role) in [("InlineMath", DocumentStyleRole.inlineMath), ("DisplayMath", .displayMath)] {
                let style = office.style(role)
                let look = OfficeTheme.Look(size: style.size?.points, color: style.foreground?.hex)
                if look != OfficeTheme.Look() { math[id] = run(look) }
            }
            let paper = hex(office.paper)
            return DOCXThemeParts(
                styles: styles(), background: paper == "FFFFFF" ? "" : "<w:background w:color=\"\(paper)\"/>",
                settings: paper == "FFFFFF" ? "" : "<w:displayBackgroundShape/>",
                unorderedList: list(.unorderedList, .unorderedMarker), orderedList: list(.orderedList, .orderedMarker),
                directProperties: direct, mathProperties: math,
                mathAlignment: justification(office.style(.displayMath).layout.alignment ?? .center, math: true),
                layout: office.layout(widestLine: widestLine, widestSpace: widestSpace), families: office.families, diagnostics: office.diagnostics)
        }

        func styles() -> String {
            let base = office.base
            var xml =
                "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
                + "<w:styles xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">"
                + "<w:docDefaults><w:rPrDefault><w:rPr>"
                + run(.init(font: base.font, size: base.size, color: base.color))
                + "</w:rPr></w:rPrDefault><w:pPrDefault/></w:docDefaults>\n"
            for style in office.paragraphs() { xml += paragraph(style) + "\n" }
            for style in office.characters(combined: true) {
                xml +=
                    "<w:style w:type=\"character\" w:styleId=\"\(style.id)\"><w:name w:val=\"\(style.name)\"/>"
                    + (style.isCombined ? "<w:semiHidden/>" : "<w:qFormat/>")
                    + "<w:rPr>\(run(style.look, box: style.box))</w:rPr></w:style>\n"
            }
            return xml + table() + "</w:styles>\n"
        }

        // MARK: Paragraphs

        func paragraph(_ style: OfficeTheme.Paragraph) -> String {
            var properties = ""
            if style.keepsWithNext { properties += "<w:keepNext/>" }
            properties += borders(style.box)
            if let fill = style.box.fill { properties += shading(fill) }
            // A line may grow for a picture, which an exact height would cut off.
            let height =
                style.isEmpty
                ? "w:line=\"\(twips(style.lineHeight))\" w:lineRule=\"exact\""
                : "w:line=\"\(twips(style.lineHeight))\" w:lineRule=\"atLeast\""
            properties += "<w:spacing w:before=\"\(twips(style.before))\" w:after=\"\(twips(style.after))\" \(height)/>"
            let left = twips(style.indent + room(style.box.left, in: style.box))
            let right = twips(room(style.box.right, in: style.box))
            let first = twips(style.firstLineIndent)
            if left != 0 || right != 0 || first != 0 {
                properties += "<w:ind w:left=\"\(left)\" w:right=\"\(right)\""
                if first > 0 { properties += " w:firstLine=\"\(first)\"" }
                if first < 0 { properties += " w:hanging=\"\(-first)\"" }
                properties += "/>"
            }
            if style.alignment != .start { properties += "<w:jc w:val=\"\(justification(style.alignment))\"/>" }
            if let level = style.outlineLevel { properties += "<w:outlineLvl w:val=\"\(level - 1)\"/>" }
            var look = style.look
            // Word starts from upright, regular text without lines.
            if look.bold == false { look.bold = nil }
            if look.italic == false { look.italic = nil }
            if look.underline == false { look.underline = nil }
            if look.strike == false { look.strike = nil }
            return "<w:style w:type=\"paragraph\"\(style.id == "Normal" ? " w:default=\"1\"" : "") w:styleId=\"\(style.id)\">"
                + "<w:name w:val=\"\(style.name)\"/><w:qFormat/><w:pPr>\(properties)</w:pPr>"
                + "<w:rPr>\(run(look))</w:rPr></w:style>"
        }

        /// The lines of a box. Word fills the space up to a line, so where
        /// a padding has none, one in the color of the background stands in.
        func sides(_ box: OfficeTheme.Box) -> [(name: String, line: OfficeTheme.Line, space: Double)] {
            guard box.shows else { return [] }
            return [("top", box.top, box.block), ("left", box.left, box.inline), ("bottom", box.bottom, box.block), ("right", box.right, box.inline)]
                .compactMap { name, line, padding in
                    if let line { return (name, line, padding) }
                    guard padding > 0 else { return nil }
                    // The quarter point that the line takes belongs to the padding.
                    let filler = OfficeTheme.Line(width: 0.25, color: box.fill ?? office.paper, pattern: .solid, isVisible: false)
                    return (name, filler, max(padding - 0.25, 0))
                }
        }

        func borders(_ box: OfficeTheme.Box) -> String {
            let sides = sides(box)
            guard !sides.isEmpty else { return "" }
            return "<w:pBdr>" + sides.map { border($0.name, $0.line, space: $0.space) }.joined() + "</w:pBdr>"
        }

        func border(_ name: String, _ line: OfficeTheme.Line, space: Double) -> String {
            let pattern = line.pattern == .solid ? "single" : line.pattern.rawValue
            let width = max(2, Int((min(line.width, widestLine) * 8).rounded()))
            return "<w:\(name) w:val=\"\(pattern)\" w:sz=\"\(width)\" w:space=\"\(Int(min(space, widestSpace).rounded()))\""
                + " w:color=\"\(hex(line.color))\"/>"
        }

        /// The room a box takes beside its text, no wider than Word draws it.
        func room(_ line: OfficeTheme.Line?, in box: OfficeTheme.Box) -> Double {
            box.room(line, widestLine: widestLine, widestSpace: widestSpace)
        }

        // MARK: Characters

        func run(_ look: OfficeTheme.Look, box: OfficeTheme.Box = .init()) -> String {
            var xml = ""
            if let font = look.font {
                let name = OfficePage.xml(font)
                xml += "<w:rFonts w:ascii=\"\(name)\" w:hAnsi=\"\(name)\" w:eastAsia=\"\(name)\" w:cs=\"\(name)\"/>"
            }
            xml += toggles(look)
            if let strike = look.strike { xml += strike ? "<w:strike/>" : "<w:strike w:val=\"0\"/>" }
            if let color = look.color { xml += "<w:color w:val=\"\(hex(color))\"/>" }
            // Word makes a superscript smaller by itself. With a size of its own the text is only raised.
            if look.superscript, look.size != nil {
                xml += "<w:position w:val=\"\(Int((office.base.size! * 2 / 3).rounded()))\"/>"
            }
            if let size = look.size {
                let half = max(2, Int((size * 2).rounded()))
                xml += "<w:sz w:val=\"\(half)\"/><w:szCs w:val=\"\(half)\"/>"
            }
            if let underline = look.underline { xml += "<w:u w:val=\"\(underline ? "single" : "none")\"/>" }
            xml += characterBorder(box)
            if let fill = box.fill { xml += shading(fill) }
            if look.superscript, look.size == nil { xml += "<w:vertAlign w:val=\"superscript\"/>" }
            return xml
        }

        func toggles(_ look: OfficeTheme.Look) -> String {
            var xml = ""
            if let bold = look.bold { xml += bold ? "<w:b/><w:bCs/>" : "<w:b w:val=\"0\"/><w:bCs w:val=\"0\"/>" }
            if let italic = look.italic { xml += italic ? "<w:i/><w:iCs/>" : "<w:i w:val=\"0\"/><w:iCs w:val=\"0\"/>" }
            return xml
        }

        /// Words have one line for all four sides, so only a box that is the
        /// same all around is drawn.
        func characterBorder(_ box: OfficeTheme.Box) -> String {
            let padding = max(box.inline, box.block)
            if let top = box.top, box.lines.allSatisfy({ $0 == top }) { return border("bdr", top, space: padding) }
            guard let fill = box.fill, padding > 0 else { return "" }
            return border("bdr", .init(width: 0.25, color: fill, pattern: .solid), space: padding)
        }

        // MARK: Lists and tables

        func list(_ role: DocumentStyleRole, _ markerRole: DocumentStyleRole) -> DOCXThemeParts.List {
            let marker = office.marker(markerRole)
            let properties = run(marker.look)
            let format =
                switch marker.kind {
                case .disc, .circle, .square: "bullet"
                case .decimal: "decimal"
                case .decimalLeadingZero: "decimalZero"
                case .lowerAlpha: "lowerLetter"
                case .upperAlpha: "upperLetter"
                case .lowerRoman: "lowerRoman"
                case .upperRoman: "upperRoman"
                }
            let isInside = office.style(role).layout.markerPosition == .inside
            return .init(
                format: format, text: format == "bullet" ? marker.bullet : "%1",
                suffix: isInside ? "space" : "tab", justification: isInside ? "left" : "right",
                runProperties: properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>")
        }

        func table() -> String {
            let header = office.headerCell
            let body = office.bodyCell
            func margins(_ cell: OfficeTheme.Cell, _ element: String) -> String {
                "<w:\(element)>"
                    + [("top", cell.block), ("left", cell.inline), ("bottom", cell.block), ("right", cell.inline)]
                    .map { "<w:\($0.0) w:w=\"\(twips($0.1))\" w:type=\"dxa\"/>" }.joined() + "</w:\(element)>"
            }
            let lines = ["bottom", "insideH"].map {
                "<w:\($0) w:val=\"single\" w:sz=\"6\" w:space=\"0\" w:color=\"\(hex(office.tableRule))\"/>"
            }.joined()
            return "<w:style w:type=\"table\" w:styleId=\"Grid\"><w:name w:val=\"Table Grid\"/><w:qFormat/>"
                + "<w:tblPr><w:tblBorders>\(lines)</w:tblBorders>\(margins(body, "tblCellMar"))</w:tblPr>"
                + (body.fill.map { "<w:tcPr>\(shading($0))</w:tcPr>" } ?? "")
                + "<w:tblStylePr w:type=\"firstRow\"><w:tcPr>\(shading(header.fill))\(margins(header, "tcMar"))</w:tcPr>"
                + "</w:tblStylePr></w:style>\n"
        }

        // MARK: Values

        func shading(_ fill: String?) -> String {
            "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(fill.map(hex) ?? "auto")\"/>"
        }

        func justification(_ alignment: StyleAlignment, math: Bool = false) -> String {
            switch alignment {
            case .start: "left"
            case .center: "center"
            case .end: "right"
            case .justify: math ? "left" : "both"
            }
        }

        func hex(_ color: String) -> String { String(color.dropFirst()) }
        func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }
    }
}
