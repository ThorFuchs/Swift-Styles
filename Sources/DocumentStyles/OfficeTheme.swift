// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What a style can't say in a word processor, so the writer of the document
/// has to: distances that depend on the neighbors, and widths of pictures.
/// All lengths are in points.
public struct OfficeThemeLayout: Equatable, Sendable {
    /// A bulleted or numbered list.
    public struct List: Equatable, Sendable {
        /// How far the text of a level stands to the right of the level around it.
        public let indent: Double
        /// The gap between the marker and the text to its right, or 0 if the
        /// marker stands in the first line. The marker ends at the gap, so a
        /// long number grows to the left.
        public let hanging: Double
        /// The space before the first and after the last item of an outer list.
        public let before: Double
        public let after: Double
        /// The same for a list inside a list.
        public let innerBefore: Double
        public let innerAfter: Double
    }

    /// The space between two paragraphs of the same quote, alert, list item or
    /// footnote. The space before and after of these styles is that around
    /// the whole.
    public let paragraphGap: Double
    /// The box of a quote, an alert, code or a figure.
    public struct Box: Equatable, Sendable {
        /// The space around the whole, as in the style.
        public let before: Double
        public let after: Double
        /// The room between the outer edge and the text on the left. A list
        /// inside the box adds its indent to this.
        public let indent: Double
    }

    /// The boxes, by style ID.
    public let boxes: [String: Box]
    public let unorderedList: List
    public let orderedList: List
    /// The space between list items.
    public let itemSpacing: Double
    /// The space above a task item.
    public let taskItemSpacing: Double
    /// The space around a table.
    public let tableBefore: Double
    public let tableAfter: Double
    /// The space inside a cell on the left and on the right together, at its widest.
    public let cellPadding: Double
    /// The width limits of `Image`, `Diagram` and `DisplayMath`, by style ID.
    public let figureWidths: [String: Double]
}

/// A theme as both word processors see it: every style with its values filled
/// in. ``DOCXThemeProjector`` and ``ODTThemeProjector`` only write it down.
struct OfficeTheme {
    /// How characters look. `nil` keeps what is around them.
    struct Look: Equatable {
        var font: String?
        var size: Double?
        var color: String?
        var bold: Bool?
        var italic: Bool?
        var underline: Bool?
        var strike: Bool?
        var superscript = false

        func over(_ other: Look) -> Look {
            Look(
                font: font ?? other.font, size: size ?? other.size, color: color ?? other.color,
                bold: bold ?? other.bold, italic: italic ?? other.italic, underline: underline ?? other.underline,
                strike: strike ?? other.strike, superscript: superscript || other.superscript)
        }
    }

    /// A line of a box. One without a color of its own only makes room.
    struct Line: Equatable {
        var width: Double
        var color: String
        var pattern: StyleBorderStyle
        var isVisible = true
    }

    struct Box: Equatable {
        var fill: String?
        var top: Line?
        var right: Line?
        var bottom: Line?
        var left: Line?
        var inline = 0.0
        var block = 0.0

        var lines: [Line?] { [top, right, bottom, left] }
        var hasLine: Bool { lines.contains { $0?.isVisible == true } }
        /// Whether padding shows. Without a background and lines it is only distance.
        var shows: Bool { fill != nil || hasLine }
        /// The room from the outer edge to the text on the side of a line.
        func room(_ line: Line?, widestLine: Double, widestSpace: Double) -> Double {
            shows ? min(inline, widestSpace) + min(line?.width ?? 0, widestLine) : inline
        }
    }

    struct Paragraph {
        var id: String
        var name: String
        var look: Look
        /// The distance between two lines.
        var lineHeight: Double
        var before = 0.0
        var after = 0.0
        var alignment = StyleAlignment.start
        var firstLineIndent = 0.0
        var box = Box()
        var keepsWithNext = false
        var outlineLevel: Int?
        /// The distance of the text from the margin.
        var indent = 0.0
        /// The style of a rule holds no text, so its line has no height.
        var isEmpty = false
        /// Whether it can hold several paragraphs or a box around them.
        var isBlock = false
    }

    struct Character {
        var id: String
        var name: String
        var look: Look
        var box = Box()
        /// Whether it stands for several roles at once.
        var isCombined = false
    }

    struct Cell {
        var fill: String?
        var inline: Double
        var block: Double
    }

    struct Marker {
        var kind: StyleMarkerKind
        var look: Look
        var bullet: String {
            switch kind {
            case .circle: "◦"
            case .square: "▪"
            default: "•"
            }
        }
    }

    let theme: ResolvedTheme
    let mode: ResolvedThemeMode
    let paper: String
    let base: Look

    init(theme: ResolvedTheme, mode: ThemeMode) {
        self.theme = theme
        self.mode = theme.mode(mode)
        paper = self.mode.paper.hex
        let body = self.mode.style(for: .body)
        base = Self.look(body).over(
            Look(
                font: "Times New Roman", size: ThemeLength(17).points, color: self.mode.ink.hex, bold: false,
                italic: false, underline: false, strike: false))
    }

    func style(_ role: DocumentStyleRole) -> ResolvedRoleStyle { mode.style(for: role) }

    static func look(_ style: ResolvedRoleStyle) -> Look {
        Look(
            font: style.font.map(OfficePage.family), size: style.size?.points, color: style.foreground?.hex,
            bold: style.text.weight.map { [.semibold, .bold, .bolder].contains($0) },
            italic: style.text.slant.map { $0 == .italic }, underline: style.text.decoration.map { $0 == .underline },
            strike: style.text.decoration.map { $0 == .lineThrough })
    }

    // MARK: Distances

    /// The gap between paragraphs. Neighboring gaps don't add up; the larger one counts.
    var paragraphGap: Double {
        let layout = style(.paragraph).layout
        return max(layout.before?.points ?? 0, (layout.after ?? mode.paragraphSpacing).points)
    }
    var leading: Double { style(.paragraph).layout.leading ?? mode.leading }

    /// - Parameters:
    ///   - widestLine: The widest line that the program draws beside a paragraph.
    ///   - widestSpace: The largest distance between such a line and the text.
    func layout(widestLine: Double = .infinity, widestSpace: Double = .infinity) -> OfficeThemeLayout {
        func list(_ role: DocumentStyleRole) -> OfficeThemeLayout.List {
            let layout = style(role).layout
            let size = Self.look(style(.listItem)).size ?? Self.look(style(.paragraph)).size ?? base.size!
            let indent = layout.indent?.points ?? 18
            return .init(
                indent: indent, hanging: layout.markerPosition == .inside ? 0 : min(indent, size * 0.4),
                before: max(layout.before?.points ?? 0, paragraphGap),
                after: max(layout.after?.points ?? 0, paragraphGap),
                innerBefore: layout.before?.points ?? 0, innerAfter: layout.after?.points ?? 0)
        }
        let table = style(.table).layout
        var boxes: [String: OfficeThemeLayout.Box] = [:]
        for style in paragraphs() where style.isBlock {
            boxes[style.id] = .init(before: style.before, after: style.after, indent: style.box.room(style.box.left, widestLine: widestLine, widestSpace: widestSpace))
        }
        var widths: [String: Double] = [:]
        for (role, id) in [(DocumentStyleRole.image, "Image"), (.diagram, "Diagram")] {
            if let measure = style(role).layout.measure { widths[id] = measure.points }
        }
        return OfficeThemeLayout(
            paragraphGap: paragraphGap, boxes: boxes, unorderedList: list(.unorderedList),
            orderedList: list(.orderedList), itemSpacing: itemSpacing,
            taskItemSpacing: style(.taskListItem).layout.itemSpacing?.points ?? itemSpacing,
            tableBefore: max(table.before?.points ?? 0, paragraphGap),
            tableAfter: max(table.after?.points ?? 0, paragraphGap),
            cellPadding: 2 * max(headerCell.inline, bodyCell.inline), figureWidths: widths)
    }

    var itemSpacing: Double { (style(.listItem).layout.itemSpacing ?? ThemeLength(4)).points }

    // MARK: Boxes

    static func color(_ surface: ResolvedSurface?) -> String? {
        switch surface {
        case .solid(let color)?: color.hex
        case .linear(let a, let b, _)?: mixed(a, b).hex
        case nil: nil
        }
    }

    /// The color halfway, for programs that have no gradient behind text.
    static func mixed(_ a: ThemeColorValue, _ b: ThemeColorValue) -> ThemeColorValue {
        func channel(_ shift: UInt32) -> UInt32 { (((a.rgb >> shift) & 0xFF) + ((b.rgb >> shift) & 0xFF)) / 2 }
        return ThemeColorValue(rgb: channel(16) << 16 | channel(8) << 8 | channel(0))
    }

    /// The box of a role. `bar` is the line on the left that quotes and
    /// alerts have unless the theme draws its own.
    func box(_ style: ResolvedRoleStyle, bar: String? = nil, padding: (inline: Double, block: Double)? = nil) -> Box {
        var box = Box(fill: Self.color(style.surface))
        func line(_ border: ResolvedBorder?) -> Line? {
            guard case .line(let width, let color, let pattern)? = border, width.points > 0 else { return nil }
            return Line(width: width.points, color: color.hex, pattern: pattern)
        }
        box.top = line(style.box.borderTop)
        box.right = line(style.box.borderEnd)
        box.bottom = line(style.box.borderBottom)
        box.left = line(style.box.borderStart)
        if style.box.borderStart == nil, let bar { box.left = Line(width: 2, color: bar, pattern: .solid) }
        let standard = padding ?? (box.shows ? (6, 6) : (0, 0))
        box.inline = style.box.paddingInline?.points ?? standard.inline
        box.block = style.box.paddingBlock?.points ?? standard.block
        return box
    }

    // MARK: Paragraphs

    func paragraphs() -> [Paragraph] {
        var result: [Paragraph] = []
        func paragraph(
            _ id: String, _ name: String, _ role: DocumentStyleRole, over base: Look? = nil, leading: Double? = nil,
            before: Double? = nil, after: Double? = nil, alignment: StyleAlignment = .start
        ) -> Paragraph {
            let style = style(role)
            let look = Self.look(style).over(base ?? self.base)
            return Paragraph(
                id: id, name: name, look: look,
                lineHeight: look.size! * (style.layout.leading ?? leading ?? self.leading),
                before: style.layout.before?.points ?? before ?? 0, after: style.layout.after?.points ?? after ?? 0,
                alignment: style.layout.alignment ?? alignment)
        }
        /// Padding that nothing shows is distance.
        func boxed(_ paragraph: Paragraph, _ box: Box) -> Paragraph {
            var result = paragraph
            result.box = box
            result.isBlock = true
            if !box.shows {
                result.before += box.block
                result.after += box.block
                result.box.block = 0
            }
            return result
        }
        let gap = paragraphGap

        var text = paragraph("Normal", "Normal", .paragraph, after: gap)
        text.firstLineIndent = style(.paragraph).layout.firstLineIndent?.points ?? 0
        result.append(text)

        for role in DocumentStyleRole.allCases {
            guard let level = role.headingLevel else { continue }
            let size = Self.look(style(role)).over(base).size!
            var heading = paragraph(
                "Heading\(level)", "heading \(level)", role, leading: 1.2, before: size * 0.8, after: size * 0.4)
            heading.keepsWithNext = true
            heading.outlineLevel = level
            result.append(heading)
        }
        for (id, name, role) in [
            ("Title", "Title", DocumentStyleRole.documentTitle), ("Subtitle", "Subtitle", .documentSubtitle),
            ("Byline", "Byline", .documentByline), ("TOCHeading", "TOC Heading", .contentsTitle),
        ] {
            var line = paragraph(id, name, role)
            line.keepsWithNext = role == .contentsTitle
            result.append(line)
        }
        // Word knows the levels of a table of contents by these names.
        for level in 1...6 {
            var entry = paragraph("TOC\(level)", "toc \(level)", level == 1 ? .contentsChapter : .contentsEntry)
            entry.indent = Double(level - 1) * (style(.contentsEntry).layout.indent?.points ?? 0)
            result.append(entry)
        }

        let quote = style(.quote)
        result.append(
            boxed(
                paragraph("Quote", "Quote", .quote, before: gap, after: gap),
                box(quote, bar: mode.accent.hex, padding: (9, quote.surface == nil ? 0 : 6))))
        for role in DocumentStyleRole.allCases {
            guard let kind = role.alertKind?.capitalized else { continue }
            let style = style(role)
            var look = base
            // The color of an alert is that of its bar and title. The text keeps its own.
            let color = style.foreground?.hex
            look.color = Self.look(self.style(.paragraph)).over(base).color
            var alert = paragraph("Alert\(kind)", "Alert \(kind)", role, over: look, before: gap, after: gap)
            alert.look.color = look.color
            alert = boxed(alert, box(style, bar: color ?? mode.accent.hex, padding: (9, style.surface == nil ? 0 : 6)))
            result.append(alert)
            alert.id += "Title"
            alert.name += " Title"
            alert.look.bold = true
            alert.look.color = color ?? look.color
            alert.keepsWithNext = true
            result.append(alert)
        }
        let code = style(.code)
        result.append(
            boxed(paragraph("Code", "Code", .code, before: gap, after: gap), box(code, padding: code.surface == nil && !box(code).hasLine ? (0, 0) : (9, 6))))

        for (id, name, role) in [
            ("DisplayMath", "Display Math", DocumentStyleRole.displayMath), ("Diagram", "Diagram", .diagram),
            ("Image", "Image", .image),
        ] {
            var figure = paragraph(id, name, role, before: gap, after: gap, alignment: .center)
            figure.box = Box()
            if role == .displayMath {
                // Word sets formulas in its math font.
                figure.look.font = base.font
            } else {
                figure.look = base
                figure.lineHeight = base.size! * leading
            }
            result.append(boxed(figure, box(style(role))))
        }
        result.append(paragraph("Caption", "caption", .figureCaption, before: 6, after: gap, alignment: .center))

        let list = paragraph("ListItem", "List Item", .listItem, over: text.look, after: itemSpacing)
        result.append(list)
        var task = paragraph("TaskItem", "Task Item", .taskListItem, over: list.look, after: itemSpacing)
        task.lineHeight = task.look.size! * (style(.taskListItem).layout.leading ?? style(.listItem).layout.leading ?? leading)
        task.alignment = style(.taskListItem).layout.alignment ?? list.alignment
        result.append(task)

        var header = paragraph("TableHeader", "Table Header", .tableHeader)
        header.look.bold = Self.look(style(.tableHeader)).bold ?? true
        header.keepsWithNext = true
        result += [header, paragraph("TableText", "Table Text", .tableBodyCell)]
        result.append(paragraph("FootnoteText", "footnote text", .footnote, leading: mode.leading))
        for (id, name, role) in [
            ("RendererDiagnostic", "Renderer Diagnostic", DocumentStyleRole.rendererDiagnostic),
            ("UnsupportedContent", "Unsupported Content", .unsupportedContent),
        ] {
            result.append(boxed(paragraph(id, name, role, before: gap, after: gap), box(style(role))))
        }

        let rule = style(.thematicBreak)
        var line = paragraph("Rule", "Horizontal Rule", .thematicBreak, before: gap, after: gap)
        line.before = max(line.before, gap)
        line.after = max(line.after, gap)
        line.look = base
        line.isEmpty = true
        line.lineHeight = 1
        line.box.bottom = Line(width: 0.75, color: rule.foreground?.hex ?? mode.rule.hex, pattern: .solid)
        result.append(line)
        return result
    }

    // MARK: Characters

    /// The roles that words can have at the same time, in the order in which a later one wins.
    static let inlineRoles: [(role: DocumentStyleRole, id: String, name: String)] = [
        (.strong, "Strong", "Strong"), (.emphasis, "Emphasis", "Emphasis"),
        (.strikethrough, "Strikethrough", "Strikethrough"), (.link, "Hyperlink", "Hyperlink"),
        (.inlineCode, "InlineCode", "Inline Code"),
    ]

    static let inlineMath = "InlineMath"

    private func inline(_ role: DocumentStyleRole) -> Character {
        let style = style(role)
        var result = Character(id: "", name: "", look: Self.look(style))
        // `none` takes a decoration away only from the role itself.
        if result.look.underline == false { result.look.underline = nil }
        if result.look.strike == false { result.look.strike = nil }
        if role == .inlineCode {
            result.box = box(style, padding: style.surface == nil && !box(style).hasLine ? (0, 0) : (1.5, 1.5))
        }
        return result
    }

    /// The character styles. Characters have only one in Word, so with
    /// `combined` there is one for each set of roles.
    func characters(combined: Bool) -> [Character] {
        let roles = Self.inlineRoles
        var result: [Character] = []
        for set in 1..<(1 << roles.count) {
            let chosen = roles.indices.filter { set & (1 << $0) != 0 }
            guard combined || chosen.count == 1 else { continue }
            var style = Character(id: "", name: "", look: Look(), isCombined: chosen.count > 1)
            for index in chosen {
                let part = inline(roles[index].role)
                style.id += roles[index].id
                style.name += (style.name.isEmpty ? "" : " ") + roles[index].name
                style.look = part.look.over(style.look)
                if part.box != Box() { style.box = part.box }
            }
            result.append(style)
        }
        result.sort { !$0.isCombined && $1.isCombined }
        var reference = Self.look(style(.footnoteReference))
        reference.superscript = true
        result.append(Character(id: "FootnoteReference", name: "footnote reference", look: reference))
        let math = style(.inlineMath)
        result.append(
            Character(
                id: Self.inlineMath, name: "Inline Math", look: Look(size: math.size?.points, color: math.foreground?.hex)))
        for (id, name, role) in [
            ("CheckedMarker", "Checked Marker", DocumentStyleRole.checkedMarker),
            ("UncheckedMarker", "Unchecked Marker", .uncheckedMarker),
        ] {
            let style = style(role)
            result.append(Character(id: id, name: name, look: Self.look(style), box: Box(fill: Self.color(style.surface))))
        }
        for role in DocumentStyleRole.allCases {
            guard let token = role.codeToken?.capitalized else { continue }
            result.append(Character(id: "Code" + token, name: "Code " + token, look: Self.look(style(role))))
        }
        return result
    }

    // MARK: Lists and tables

    func marker(_ role: DocumentStyleRole) -> Marker {
        let style = style(role)
        return Marker(kind: style.marker ?? (role == .orderedMarker ? .decimal : .disc), look: Self.look(style))
    }

    var headerCell: Cell { cell([.tableHeader, .tableHeaderRow, .table]) }
    var bodyCell: Cell { cell([.tableBodyCell, .tableBodyRow, .table]) }
    var tableRule: String { style(.table).foreground?.hex ?? mode.rule.hex }

    /// The fill of a cell covers that of its row, which covers that of the table.
    private func cell(_ roles: [DocumentStyleRole]) -> Cell {
        let box = style(roles[0]).box
        return Cell(
            fill: roles.lazy.compactMap { Self.color(style($0).surface) }.first,
            inline: box.paddingInline?.points ?? 5, block: box.paddingBlock?.points ?? 4)
    }

    /// The families, in the order of their first use.
    var families: [String] {
        var result: [String] = []
        let looks = paragraphs().map(\.look) + characters(combined: false).map(\.look)
            + [marker(.unorderedMarker).look, marker(.orderedMarker).look]
        for font in looks.compactMap(\.font) where !result.contains(font) { result.append(font) }
        return result
    }

    var diagnostics: [ThemeDiagnostic] {
        theme.diagnostics.filter { $0.issue != .fontFallback && $0.mode == mode.mode }
    }
}
