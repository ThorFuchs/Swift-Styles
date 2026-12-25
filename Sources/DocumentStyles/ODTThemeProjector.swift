// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A theme as the parts of an OpenDocument text.
///
/// The parts belong to a document that something else writes. The writer
///
/// 1. puts ``styles`` in `office:styles` of `styles.xml`,
/// 2. puts ``tableStyles`` in `office:automatic-styles` of `content.xml`,
/// 3. adds ``pageProperties`` to the page layout, unless the parts of a page
///    style bring their own,
/// 4. puts ``settings`` in the configuration settings of `settings.xml`,
/// 5. gives paragraphs, characters, lists and tables the style names in
///    `Docs/OfficeElements.md`,
/// 6. takes the distances that no style can hold from ``layout``,
/// 7. wraps the content of a formula in a MathML `mstyle` with
///    ``mathProperties``.
public struct ODTThemeParts: Equatable, Sendable {
    /// Elements for `office:styles`.
    public let styles: String
    /// The styles of tables and their cells, for `office:automatic-styles`
    /// of `content.xml`. LibreOffice ignores them among the named styles.
    public let tableStyles: String
    /// Elements for the `config:config-item-set` named
    /// `ooo:configuration-settings`. LibreOffice adds up the space after a
    /// paragraph and before the next one unless they say that the larger one
    /// counts, as in CSS and in Word.
    public let settings: String
    /// Attributes for `style:page-layout-properties`: the color of the paper.
    public let pageProperties: String
    /// Attributes for an `mstyle` element around the content of a formula, by
    /// the ID `InlineMath` or `DisplayMath`. A formula is an object of its own
    /// and doesn't take the color and the size of the text around it.
    public let mathProperties: [String: String]
    public let layout: OfficeThemeLayout
    /// The families the styles name. A word processor replaces one that isn't
    /// installed.
    public let families: [String]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a theme into the styles of an OpenDocument text, for one mode: a
/// document has no light and dark version.
public enum ODTThemeProjector {
    public static func parts(for theme: ResolvedTheme, mode: ThemeMode = .light) -> ODTThemeParts {
        Writer(office: OfficeTheme(theme: theme, mode: mode)).write()
    }

    private struct Writer {
        let office: OfficeTheme

        func write() -> ODTThemeParts {
            let paper = office.paper
            let base = office.base
            var math: [String: String] = [:]
            for (id, role) in [("InlineMath", DocumentStyleRole.inlineMath), ("DisplayMath", .displayMath)] {
                let style = office.style(role)
                math[id] =
                    ((style.foreground?.hex ?? base.color).map { " mathcolor=\"\($0)\"" } ?? "")
                    + ((style.size?.points ?? base.size).map { " mathsize=\"\(points($0))\"" } ?? "")
            }
            return ODTThemeParts(
                styles: styles(), tableStyles: tables(),
                settings: "<config:config-item config:name=\"AddParaTableSpacing\" config:type=\"boolean\">false</config:config-item>",
                pageProperties: paper == "#FFFFFF"
                    ? ""
                    : "fo:background-color=\"\(paper)\" draw:fill=\"solid\" draw:fill-color=\"\(paper)\" draw:background-size=\"full\"",
                mathProperties: math,
                layout: office.layout(), families: office.families, diagnostics: office.diagnostics)
        }

        func styles() -> String {
            let base = office.base
            var xml =
                "<style:default-style style:family=\"paragraph\"><style:paragraph-properties fo:margin-top=\"0pt\" fo:margin-bottom=\"0pt\"/>"
                + "<style:text-properties\(text(.init(font: base.font, size: base.size, color: base.color)))/></style:default-style>\n"
            for var style in office.paragraphs() {
                // The formula is an object with `mathProperties`, so only its place and its box are the paragraph's.
                if style.id == "DisplayMath" {
                    style.look = base
                    style.lineHeight = base.size! * office.leading
                }
                xml += paragraph(style) + "\n"
            }
            for style in office.characters(combined: false) where style.id != OfficeTheme.inlineMath {
                xml +=
                    element(style.id, name: style.name, family: "text")
                    + "<style:text-properties\(text(style.look))\(box(style.box))/></style:style>\n"
            }
            for (id, name, marker) in [
                ("BulletMarker", "Bullet Marker", office.marker(.unorderedMarker)),
                ("NumberMarker", "Number Marker", office.marker(.orderedMarker)),
            ] {
                xml +=
                    element(id, name: name, family: "text") + "<style:text-properties\(text(marker.look))/></style:style>\n"
            }
            return xml + lists()
        }

        func element(_ id: String, name: String, family: String, extra: String = "") -> String {
            "<style:style style:name=\"\(id)\" style:display-name=\"\(name)\" style:family=\"\(family)\"\(extra)>"
        }

        // MARK: Paragraphs

        func paragraph(_ style: OfficeTheme.Paragraph) -> String {
            var properties =
                " fo:margin-top=\"\(points(style.before))\" fo:margin-bottom=\"\(points(style.after))\""
                + (style.isEmpty
                    ? " fo:line-height=\"\(points(style.lineHeight))\""
                    : " style:line-height-at-least=\"\(points(style.lineHeight))\"")
            // The margins of a list stand in the list, and a style with its own would replace them.
            if !["ListItem", "TaskItem"].contains(style.id) {
                let room = style.box.shows ? 0 : style.box.inline
                properties += " fo:margin-left=\"\(points(room + style.indent))\" fo:margin-right=\"\(points(room))\""
            }
            if style.firstLineIndent != 0 { properties += " fo:text-indent=\"\(points(style.firstLineIndent))\"" }
            properties += " fo:text-align=\"\(style.alignment.rawValue)\""
            if style.keepsWithNext { properties += " fo:keep-with-next=\"always\"" }
            if style.box.shows { properties += box(style.box) }
            let outline = style.outlineLevel.map { " style:default-outline-level=\"\($0)\"" } ?? ""
            return element(style.id, name: style.name, family: "paragraph", extra: outline)
                + "<style:paragraph-properties\(properties)/><style:text-properties\(text(style.look))/></style:style>"
        }

        func box(_ box: OfficeTheme.Box) -> String {
            var result = ""
            if let fill = box.fill { result += " fo:background-color=\"\(fill)\"" }
            for (side, line, padding) in [
                ("top", box.top, box.block), ("right", box.right, box.inline), ("bottom", box.bottom, box.block),
                ("left", box.left, box.inline),
            ] {
                if let line {
                    result += " fo:border-\(side)=\"\(points(line.width)) \(line.pattern.rawValue) \(line.color)\""
                } else if padding > 0, box.shows {
                    // A word processor keeps the padding only beside a line.
                    result += " fo:border-\(side)=\"0.25pt solid \(box.fill ?? office.paper)\""
                }
                if padding > 0, box.shows { result += " fo:padding-\(side)=\"\(points(line == nil ? max(padding - 0.25, 0) : padding))\"" }
            }
            return result
        }

        // MARK: Characters

        func text(_ look: OfficeTheme.Look) -> String {
            var result = ""
            if let font = look.font {
                let name = OfficePage.xml(font)
                result += " fo:font-family=\"\(name)\" style:font-family-asian=\"\(name)\" style:font-family-complex=\"\(name)\""
            }
            if let size = look.size {
                result += " fo:font-size=\"\(points(size))\" style:font-size-asian=\"\(points(size))\" style:font-size-complex=\"\(points(size))\""
            }
            if let color = look.color { result += " fo:color=\"\(color)\"" }
            if let bold = look.bold {
                let weight = bold ? "bold" : "normal"
                result += " fo:font-weight=\"\(weight)\" style:font-weight-asian=\"\(weight)\" style:font-weight-complex=\"\(weight)\""
            }
            if let italic = look.italic {
                let slant = italic ? "italic" : "normal"
                result += " fo:font-style=\"\(slant)\" style:font-style-asian=\"\(slant)\" style:font-style-complex=\"\(slant)\""
            }
            if let underline = look.underline {
                result +=
                    underline
                    ? " style:text-underline-style=\"solid\" style:text-underline-width=\"auto\" style:text-underline-color=\"font-color\""
                    : " style:text-underline-style=\"none\""
            }
            if let strike = look.strike { result += " style:text-line-through-style=\"\(strike ? "solid" : "none")\"" }
            // With a size of its own the text is only raised.
            if look.superscript { result += " style:text-position=\"\(look.size == nil ? "super 58%" : "33% 100%")\"" }
            return result
        }

        // MARK: Lists and tables

        func lists() -> String {
            var xml = ""
            let layout = office.layout()
            for (name, suffix, role, isBoxed) in [
                ("Bullet", "", DocumentStyleRole.unorderedMarker, false), ("NumberDot", ".", .orderedMarker, false),
                ("NumberParen", ")", .orderedMarker, false), ("BoxBullet", "", .unorderedMarker, true),
                ("BoxNumberDot", ".", .orderedMarker, true), ("BoxNumberParen", ")", .orderedMarker, true),
            ] {
                let marker = office.marker(role)
                let list = role == .unorderedMarker ? layout.unorderedList : layout.orderedList
                let kind = role == .unorderedMarker ? "bullet" : "number"
                // A box starts where the first line does. So in a box the lines hang by the whole indent, and the
                // writer sets the tab, whose place depends on the box.
                let hangs = isBoxed && list.hanging > 0
                xml += "<text:list-style style:name=\"\(name)\">"
                for level in 1...10 {
                    let left = points(Double(level) * list.indent)
                    let label =
                        role == .unorderedMarker
                        ? "text:style-name=\"BulletMarker\" text:bullet-char=\"\(marker.bullet)\""
                        : "text:style-name=\"NumberMarker\" style:num-format=\"\(format(marker.kind))\" style:num-suffix=\"\(suffix)\""
                    let follow =
                        hangs
                        ? "text:label-followed-by=\"nothing\""
                        : list.hanging == 0
                        ? "text:label-followed-by=\"space\""
                        : "text:label-followed-by=\"listtab\" text:list-tab-stop-position=\"\(left)\""
                    xml +=
                        "<text:list-level-style-\(kind) text:level=\"\(level)\" \(label)>"
                        + "<style:list-level-properties text:list-level-position-and-space-mode=\"label-alignment\"\(list.hanging == 0 ? "" : " fo:text-align=\"end\"")>"
                        + "<style:list-level-label-alignment \(follow) fo:text-indent=\"\(points(-(hangs ? list.indent : list.hanging)))\" fo:margin-left=\"\(left)\"/>"
                        + "</style:list-level-properties></text:list-level-style-\(kind)>"
                }
                xml += "</text:list-style>\n"
            }
            // The box of a task is text, so its list shows no marker.
            xml += "<text:list-style style:name=\"Task\">"
            for level in 1...10 {
                xml +=
                    "<text:list-level-style-number text:level=\"\(level)\" style:num-format=\"\">"
                    + "<style:list-level-properties text:list-level-position-and-space-mode=\"label-alignment\">"
                    + "<style:list-level-label-alignment text:label-followed-by=\"nothing\" fo:text-indent=\"0pt\""
                    + " fo:margin-left=\"\(points(Double(level) * layout.unorderedList.indent))\"/>"
                    + "</style:list-level-properties></text:list-level-style-number>"
            }
            return xml + "</text:list-style>\n"
        }

        func format(_ kind: StyleMarkerKind) -> String {
            switch kind {
            case .lowerAlpha: "a"
            case .upperAlpha: "A"
            case .lowerRoman: "i"
            case .upperRoman: "I"
            // OpenDocument has no such format. This is LibreOffice's name for it; others count 1, 2, 3.
            case .decimalLeadingZero: "01, 02, 03, ..."
            default: "1"
            }
        }

        func tables() -> String {
            let layout = office.layout()
            var xml =
                "<style:style style:name=\"Table\" style:family=\"table\">"
                + "<style:table-properties table:align=\"margins\" fo:margin-top=\"\(points(layout.tableBefore))\""
                + " fo:margin-bottom=\"\(points(layout.tableAfter))\"/></style:style>\n"
            for (id, cell) in [("HeaderCell", office.headerCell), ("BodyCell", office.bodyCell)] {
                xml +=
                    "<style:style style:name=\"\(id)\" style:family=\"table-cell\">" + "<style:table-cell-properties"
                    + (cell.fill.map { " fo:background-color=\"\($0)\"" } ?? "")
                    + " fo:padding-top=\"\(points(cell.block))\" fo:padding-bottom=\"\(points(cell.block))\""
                    + " fo:padding-left=\"\(points(cell.inline))\" fo:padding-right=\"\(points(cell.inline))\""
                    + " fo:border-bottom=\"0.75pt solid \(office.tableRule)\"/></style:style>\n"
            }
            return xml
        }

        // MARK: Values

        func points(_ value: Double) -> String { TypstThemeProjector.number(value) + "pt" }
    }
}
