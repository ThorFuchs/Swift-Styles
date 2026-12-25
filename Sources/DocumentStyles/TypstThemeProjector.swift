import Foundation

/// How a theme becomes Typst.
public struct TypstThemeOptions: Sendable {
    /// The font families Typst can use, or `nil` to name every family of the
    /// theme. A family that isn't available is left out, so Typst doesn't
    /// warn about it, and the generic fallback is used.
    public var availableFamilies: Set<String>?
    /// The families that stand in for each generic family; Typst's own
    /// fonts by default.
    public var fallbacks: [GenericFontFamily: [String]]
    /// Where the module says it is, for the usage comment.
    public var path: String
    /// The app named in the module's first line.
    public var generator: String

    public init(
        availableFamilies: Set<String>? = nil,
        fallbacks: [GenericFontFamily: [String]] = TypstThemeOptions.typstFallbacks,
        path: String = "theme.typ", generator: String = "Swift-DocStudio"
    ) {
        self.availableFamilies = availableFamilies
        self.fallbacks = fallbacks
        self.path = path
        self.generator = generator
    }

    /// Fonts that every Typst has: the Typst CLI, typst.app and
    /// Swift-Typst. Typst brings no sans-serif font, so sans-serif falls
    /// back to Libertinus Serif too.
    public static let typstFallbacks: [GenericFontFamily: [String]] = [
        .serif: ["Libertinus Serif"],
        .sansSerif: ["Libertinus Serif"],
        .monospace: ["DejaVu Sans Mono"],
    ]
}

/// A theme as a Typst module.
public struct TypstThemeModule: Equatable, Sendable {
    /// The module's source.
    public let source: String
    /// The families the module names.
    public let families: [String]
    /// The families of the theme that weren't available.
    public let missingFamilies: [String]
    /// What the module can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a theme into a Typst module with a `theme` function for a show
/// rule:
///
/// ```typst
/// #import "theme.typ": theme
/// #show: theme
/// ```
///
/// `#show: theme.with(mode: "dark")` uses the dark colors. Lengths become
/// points (a CSS pixel is 0.75 pt). The line length (measure) isn't used:
/// in Typst the page decides it.
///
/// Typst has no elements for alerts and task boxes, so a document writer
/// draws them with functions of its own. The module hands them the theme's
/// values in the state ``elementsState``; see `Docs/TypstElements.md`.
public enum TypstThemeProjector {
    /// The name of the Typst state that holds the theme's values for alerts
    /// and task boxes. Its value is a dictionary that a writer's functions
    /// read; without a theme the state is empty.
    public static let elementsState = "document-styles"

    /// The lines that use a module at `path` from a file in the same folder.
    public static func importLines(path: String = "theme.typ", mode: ThemeMode = .light) -> String {
        let show = mode == .light ? "#show: theme" : "#show: theme.with(mode: \"dark\")"
        return "#import \"\(path)\": theme\n\(show)\n"
    }

    /// The module of a theme.
    public static func module(for theme: ResolvedTheme, options: TypstThemeOptions = .init()) -> TypstThemeModule {
        var writer = Writer(theme: theme, options: options)
        return writer.write()
    }

    struct Writer {
        let theme: ResolvedTheme
        let options: TypstThemeOptions
        var families: [String] = []
        var missing: [String] = []
        var diagnostics: [ThemeDiagnostic] = []
        var lines: [String] = []

        init(theme: ResolvedTheme, options: TypstThemeOptions) {
            self.theme = theme
            self.options = options
        }

        mutating func write() -> TypstThemeModule {
            let light = theme.light
            lines = [
                "// Theme “\(theme.name)”, revision \(theme.revision), made by \(options.generator).",
                "// Applying a theme again replaces this file.",
                "//",
                "// Use it at the top of the main file:",
                "//   #import \"\(options.path)\": theme",
                "//   #show: theme",
                "// or with the dark colors: #show: theme.with(mode: \"dark\")",
                "",
                "#let theme-colors = (",
            ]
            for mode in ThemeMode.allCases {
                lines.append("  \(key(mode)): (")
                for (name, value) in colors(theme.mode(mode)) {
                    lines.append("    \(name): \(value),")
                }
                let palette = theme.mode(mode).palette.map(rgb)
                lines.append("    palette: (\(palette.joined(separator: ", "))\(palette.count == 1 ? "," : "")),")
                lines.append("  ),")
            }
            lines.append(")")
            lines.append("")
            lines.append("#let theme(mode: \"light\", body) = {")
            lines.append("  let c = theme-colors.at(mode)")
            lines.append("  set page(fill: c.paper)")

            let body = light.style(for: .body)
            var bodyText = textArguments(body, role: .body)
            bodyText.append("fill: c.body")
            lines.append("  set text(\(bodyText.joined(separator: ", ")))")
            let paragraph = light.style(for: .paragraph)
            let lineGap = em(leading(paragraph.layout.leading ?? light.leading))
            var par = ["leading: \(lineGap)"]
            // CSS adds the paragraph margin to the line box. Typst's `spacing` replaces the leading
            // between the last line of one paragraph and the first of the next, so the same visible
            // gap is the leading plus the margin.
            par.append("spacing: \(lineGap) + \(pt(paragraph.layout.after ?? light.paragraphSpacing))")
            if paragraph.layout.alignment == .justify { par.append("justify: true") }
            if let indent = paragraph.layout.firstLineIndent { par.append("first-line-indent: \(pt(indent))") }
            lines.append("  set par(\(par.joined(separator: ", ")))")
            if let alignment = paragraph.layout.alignment, alignment != .justify, alignment != .start {
                lines.append("  show par: set align(\(alignment == .center ? "center" : "end"))")
            }
            var paragraphText = textArguments(paragraph, role: .paragraph)
            if paragraph.foreground != nil { paragraphText.append("fill: c.paragraph") }
            if !paragraphText.isEmpty { lines.append("  show par: set text(\(paragraphText.joined(separator: ", ")))") }

            for role in DocumentStyleRole.allCases {
                guard let level = role.headingLevel else { continue }
                let style = light.style(for: role)
                let selector = "heading.where(level: \(level))"
                var text = textArguments(style, role: role)
                if style.foreground != nil { text.append("fill: c.\(colorKey(role))") }
                if !text.isEmpty { lines.append("  show \(selector): set text(\(text.joined(separator: ", ")))") }
                var block: [String] = []
                if let before = style.layout.before { block.append("above: \(pt(before))") }
                if let after = style.layout.after { block.append("below: \(pt(after))") }
                if !block.isEmpty { lines.append("  show \(selector): set block(\(block.joined(separator: ", ")))") }
                if let leading = style.layout.leading {
                    lines.append("  show \(selector): set par(leading: \(em(self.leading(leading))))")
                }
            }

            inline(.link, selector: "link", light: light)
            inline(.strong, selector: "strong", light: light)
            inline(.emphasis, selector: "emph", light: light)

            // Block quotes: text, background, spacing.
            let quote = light.style(for: .quote)
            let quoteSelector = "quote.where(block: true)"
            var quoteText = textArguments(quote, role: .quote)
            if quote.foreground != nil { quoteText.append("fill: c.\(colorKey(.quote))") }
            if !quoteText.isEmpty {
                lines.append("  show \(quoteSelector): set text(\(quoteText.joined(separator: ", ")))")
            }
            let quoteIsBlock = quote.surface != nil || quote.layout.before != nil || quote.layout.after != nil
            if quoteIsBlock || !quote.box.isEmpty {
                var quoteBlock = quote.surface == nil ? [] : ["fill: c.\(fillKey(.quote))"]
                quoteBlock.append("width: 100%")
                // Typst indents a quote by 1 em itself. A padding of the theme includes that indent.
                quoteBlock += box(
                    quote, inset: quoteIsBlock || quote.box.hasLine ? ("12pt", "8pt") : ("0pt", "0pt"), radius: nil)
                if let before = quote.layout.before { quoteBlock.append("above: \(pt(before))") }
                if let after = quote.layout.after { quoteBlock.append("below: \(pt(after))") }
                lines.append("  show \(quoteSelector): it => block(\(quoteBlock.joined(separator: ", ")), it)")
            }
            lineHeight(quote, selector: quoteSelector)

            // Code: the font for all raw text, size, color and background
            // for blocks.
            let code = light.style(for: .code)
            if let font = code.font { lines.append("  show raw: set text(font: \(fontList(font, role: .code)))") }
            var codeText: [String] = []
            if let size = code.size { codeText.append("size: \(pt(size))") }
            if let weight = code.text.weight { codeText.append("weight: \(self.weight(weight))") }
            if let slant = code.text.slant { codeText.append("style: \"\(slant.rawValue)\"") }
            if code.foreground != nil { codeText.append("fill: c.\(colorKey(.code))") }
            if !codeText.isEmpty {
                lines.append("  show raw.where(block: true): set text(\(codeText.joined(separator: ", ")))")
            }
            if code.surface != nil || !code.box.isEmpty {
                lines.append(
                    "  show raw.where(block: true): it => block(\(box(code).joined(separator: ", ")), width: 100%, it)")
            }

            codeTokens(light)

            // Inline code: text and a background box.
            let inlineCode = light.style(for: .inlineCode)
            var inlineCodeText = textArguments(inlineCode, role: .inlineCode)
            if inlineCode.foreground != nil { inlineCodeText.append("fill: c.\(colorKey(.inlineCode))") }
            if !inlineCodeText.isEmpty {
                lines.append("  show raw.where(block: false): set text(\(inlineCodeText.joined(separator: ", ")))")
            }
            if inlineCode.surface != nil {
                // As in CSS, the space above and below doesn't move the lines of the paragraph.
                let inline = inlineCode.box
                var arguments = ["fill: c.\(fillKey(.inlineCode))"]
                arguments.append("inset: (x: \(inline.paddingInline.map(pt) ?? "2pt"))")
                arguments.append("outset: (y: \(inline.paddingBlock.map(pt) ?? "2pt"))")
                if let stroke = stroke(inline, role: .inlineCode) { arguments.append(stroke) }
                arguments.append("radius: \(inline.radius.map(pt) ?? "2pt")")
                lines.append("  show raw.where(block: false): it => box(\(arguments.joined(separator: ", ")), it)")
            }
            inline(.strikethrough, selector: "strike", light: light)
            switch light.style(for: .strikethrough).text.decoration {
            case StyleTextDecoration.none?: lines.append("  show strike: it => it.body")
            case .underline?: lines.append("  show strike: it => underline(it.body)")
            case .lineThrough?, nil: break
            }

            // Thematic breaks: the full-width lines Swift-MD writes.
            let rule = light.style(for: .thematicBreak)
            if rule.foreground != nil {
                lines.append(
                    "  show line.where(length: 100%): set line(stroke: 0.5pt + c.\(colorKey(.thematicBreak)))")
            }
            let ruleSpace = space(rule)
            if !ruleSpace.isEmpty {
                lines.append(
                    "  show line.where(length: 100%): it => block(\(ruleSpace.joined(separator: ", ")), it)")
            }

            // Tables: rules, row backgrounds, header and body cells.
            let tableStyle = light.style(for: .table)
            let header = light.style(for: .tableHeader)
            let headerRow = light.style(for: .tableHeaderRow)
            let bodyRow = light.style(for: .tableBodyRow)
            let lineKey = tableStyle.foreground != nil ? colorKey(.table) : "rule"
            var table = ["stroke: 0.5pt + c.\(lineKey)"]
            // As in CSS, the fill of a cell covers that of its row, which covers that of the table.
            let cell = light.style(for: .tableBodyCell)
            func fill(_ styles: [ResolvedRoleStyle]) -> String? {
                styles.first { $0.surface != nil }.map { "c.\(fillKey($0.role))" }
            }
            let headerFill = fill([header, headerRow, tableStyle])
            let bodyFill = fill([cell, bodyRow, tableStyle])
            switch (headerFill, bodyFill) {
            case (let head?, let body?): table.append("fill: (_, y) => if y == 0 { \(head) } else { \(body) }")
            case (let head?, nil): table.append("fill: (_, y) => if y == 0 { \(head) }")
            case (nil, let body?): table.append("fill: (_, y) => if y > 0 { \(body) }")
            case (nil, nil): break
            }
            if let inset = cellInset(header: header.box, body: cell.box) {
                table.append(inset)
            }
            lines.append("  set table(\(table.joined(separator: ", ")))")
            let tableBlock = space(tableStyle)
            if !tableBlock.isEmpty {
                lines.append("  show table: set block(\(tableBlock.joined(separator: ", ")))")
            }
            var headerText = textArguments(header, role: .tableHeader)
            if header.text.weight == nil { headerText.append("weight: \"bold\"") }
            if header.foreground != nil { headerText.append("fill: c.\(colorKey(.tableHeader))") }
            lines.append("  show table.cell.where(y: 0): set text(\(headerText.joined(separator: ", ")))")
            var cellText = textArguments(cell, role: .tableBodyCell)
            if cell.foreground != nil { cellText.append("fill: c.\(colorKey(.tableBodyCell))") }
            if !cellText.isEmpty {
                lines.append(
                    "  show table.cell: it => if it.y > 0 { set text(\(cellText.joined(separator: ", "))); it } "
                        + "else { it }")
            }

            // Math: text of inline and display formulas.
            for (role, block) in [(DocumentStyleRole.inlineMath, false), (.displayMath, true)] {
                let style = light.style(for: role)
                var text = textArguments(style, role: role)
                if style.foreground != nil { text.append("fill: c.\(colorKey(role))") }
                if !text.isEmpty {
                    lines.append(
                        "  show math.equation.where(block: \(block)): set text(\(text.joined(separator: ", ")))")
                }
            }
            figures(light)

            // Footnotes: the notes and the reference marks.
            let footnote = light.style(for: .footnote)
            var footnoteText = textArguments(footnote, role: .footnote)
            if footnote.foreground != nil { footnoteText.append("fill: c.\(colorKey(.footnote))") }
            if !footnoteText.isEmpty {
                lines.append("  show footnote.entry: set text(\(footnoteText.joined(separator: ", ")))")
            }
            lineHeight(footnote, selector: "footnote.entry")
            // Typst's own line above the notes, in the theme's color; it is black otherwise, also on dark paper.
            lines.append("  set footnote.entry(separator: line(length: 30%, stroke: 0.5pt + c.rule))")
            if let before = footnote.layout.before {
                lines.append("  set footnote.entry(clearance: \(pt(before)))")
            }
            let reference = light.style(for: .footnoteReference)
            var referenceText = textArguments(reference, role: .footnoteReference)
            if reference.foreground != nil { referenceText.append("fill: c.\(colorKey(.footnoteReference))") }
            if !referenceText.isEmpty {
                lines.append("  show footnote: set text(\(referenceText.joined(separator: ", ")))")
            }

            contents(light)
            lists(light)
            elements(light)
            lines.append("  body")
            lines.append("}")
            let source = lines.joined(separator: "\n") + "\n"
            let filtered = theme.diagnostics.filter { $0.issue != .fontFallback }
            return TypstThemeModule(
                source: source, families: families, missingFamilies: missing, diagnostics: filtered + diagnostics)
        }

        /// Figures: images (`figure` of kind `image`), and the figures of
        /// kind `md-diagram` and `md-math` that a writer puts drawn
        /// diagrams and formulas in. Spacing, background and captions.
        mutating func figures(_ light: ResolvedThemeMode) {
            for (role, kind) in [
                (DocumentStyleRole.image, "image"), (.diagram, "\"md-diagram\""), (.displayMath, "\"md-math\""),
            ] {
                let style = light.style(for: role)
                let selector = "figure.where(kind: \(kind))"
                var block: [String] = []
                if let before = style.layout.before { block.append("above: \(pt(before))") }
                if let after = style.layout.after { block.append("below: \(pt(after))") }
                if !block.isEmpty { lines.append("  show \(selector): set block(\(block.joined(separator: ", ")))") }
                if let alignment = style.layout.alignment, alignment != .center {
                    lines.append("  show \(selector): set align(\(alignment == .end ? "end" : "start"))")
                }
                if style.surface != nil || !style.box.isEmpty {
                    lines.append("  show \(selector): it => block(\(box(style).joined(separator: ", ")), it)")
                }
            }
            let caption = light.style(for: .figureCaption)
            var text = textArguments(caption, role: .figureCaption)
            if caption.foreground != nil { text.append("fill: c.\(colorKey(.figureCaption))") }
            if !text.isEmpty { lines.append("  show figure.caption: set text(\(text.joined(separator: ", ")))") }
            let captionSpace = [("top", caption.layout.before), ("bottom", caption.layout.after)]
                .compactMap { side, length in length.map { "\(side): \(pt($0))" } }
            if !captionSpace.isEmpty {
                lines.append("  show figure.caption: it => pad(\(captionSpace.joined(separator: ", ")), it)")
            }
            if let alignment = caption.layout.alignment, alignment != .center {
                // The caption is only as wide as its text, so it needs the width to align in.
                lines.append(
                    "  show figure.caption: it => block(width: 100%, align(\(alignment == .end ? "end" : "start"), it))")
            }
        }

        /// Typst's `outline`. A role that the theme leaves alone keeps Typst's own look.
        mutating func contents(_ light: ResolvedThemeMode) {
            func isSet(_ role: DocumentStyleRole) -> Bool { theme.assignedProperties[role]?.isEmpty == false }
            func arguments(_ style: ResolvedRoleStyle) -> String {
                var text = textArguments(style, role: style.role)
                text.append("fill: c.\(style.foreground == nil ? "body" : colorKey(style.role))")
                return text.joined(separator: ", ")
            }
            if isSet(.contentsTitle) {
                // The title is a heading of level 1 inside the outline.
                let style = light.style(for: .contentsTitle)
                var rules = ["set text(\(arguments(style)))", "set block(\(lineSpace(style, light).joined(separator: ", ")))"]
                if let leading = style.layout.leading { rules.append("set par(leading: \(em(self.leading(leading))))") }
                if let alignment = style.layout.alignment {
                    rules.append(alignment == .justify ? "set par(justify: true)" : "set align(\(alignment.rawValue))")
                }
                lines.append("  show outline: set heading(numbering: none)")
                lines.append("  show outline: it => { show heading: head => { \(rules.joined(separator: "; ")); block(head.body) }; it }")
            }
            guard isSet(.contentsEntry) || isSet(.contentsChapter) else { return }
            let entry = light.style(for: .contentsEntry)
            lines.append("  set outline(indent: \(pt(entry.layout.indent ?? ThemeLength(0))))")
            for (style, selector) in [
                (entry, "outline.entry"), (light.style(for: .contentsChapter), "outline.entry.where(level: 1)"),
            ] {
                lines.append("  show \(selector): set text(\(arguments(style)))")
                // Entries stand as close as the lines of a paragraph, plus their own space.
                let gap = em(leading(style.layout.leading ?? light.leading))
                let space = [("above", style.layout.before), ("below", style.layout.after)].map { name, length in
                    "\(name): \(gap) + \(pt(length ?? ThemeLength(0)))"
                }
                lines.append("  show \(selector): set block(\(space.joined(separator: ", ")))")
                lineHeight(style, selector: selector)
            }
        }

        /// The lines of the title block, for the functions of the document writer.
        mutating func titleBlock(_ style: ResolvedRoleStyle, _ light: ResolvedThemeMode) -> [String] {
            var text = textArguments(style, role: style.role)
            if style.foreground != nil { text.append("fill: c.\(colorKey(style.role))") }
            var values = ["text: (\(text.joined(separator: ", "))\(text.count == 1 ? "," : ""))"]
            if text.isEmpty { values = [] }
            values.append("block: (\(lineSpace(style, light).joined(separator: ", ")))")
            var paragraph = style.layout.leading.map { ["leading: \(em(leading($0)))"] } ?? []
            if style.layout.alignment == .justify { paragraph.append("justify: true") }
            if !paragraph.isEmpty { values.append("par: (\(paragraph.joined(separator: ", ")))") }
            if let alignment = style.layout.alignment, alignment != .justify {
                values.append("align: \(alignment.rawValue)")
            }
            return values
        }

        /// The line height of a block that isn't a paragraph of the text.
        mutating func lineHeight(_ style: ResolvedRoleStyle, selector: String) {
            guard let leading = style.layout.leading else { return }
            lines.append("  show \(selector): set par(leading: \(em(self.leading(leading))))")
        }

        /// The space around a line with text above and below it. CSS adds margins to the line boxes, so half the
        /// gap between the lines of each side belongs to the distance.
        func lineSpace(_ style: ResolvedRoleStyle, _ light: ResolvedThemeMode) -> [String] {
            let own = em(leading(style.layout.leading ?? light.leading) / 2)
            let text = leading(light.leading) / 2 * (light.style(for: .body).size?.points ?? 12)
            return [("above", style.layout.before), ("below", style.layout.after)].map { name, length in
                "\(name): \(own) + \(number((length?.points ?? 0) + text))pt"
            }
        }

        /// The space around a block. Zero leaves the gap to the neighbor, as margins in CSS do; written
        /// out, Typst would set the block right under the baseline of the text above.
        func space(_ style: ResolvedRoleStyle) -> [String] {
            var result: [String] = []
            if let before = style.layout.before, before.value > 0 { result.append("above: \(pt(before))") }
            if let after = style.layout.after, after.value > 0 { result.append("below: \(pt(after))") }
            return result
        }

        /// Alerts, task boxes and the title block, for the functions of the document writer. Each entry holds arguments of
        /// Typst functions, and only what the theme says; the writer has the defaults.
        mutating func elements(_ light: ResolvedThemeMode) {
            var entries: [String] = []
            for role in DocumentStyleRole.allCases {
                let style = light.style(for: role)
                var values: [String] = []
                if role.isTitleBlock {
                    values = titleBlock(style, light)
                } else if role.isAlert {
                    let block = alertBox(style) + space(style)
                    if !block.isEmpty { values.append("block: (\(block.joined(separator: ", ")))") }
                    let text = textArguments(style, role: role)
                    if !text.isEmpty { values.append("text: (\(text.joined(separator: ", ")))") }
                    if style.foreground != nil { values.append("title: (fill: c.\(colorKey(role)))") }
                } else if role.isTaskMarker {
                    if style.foreground != nil { values.append("paint: c.\(colorKey(role))") }
                    if let size = style.size { values.append("size: \(pt(size))") }
                    if style.surface != nil { values.append("fill: c.\(fillKey(role))") }
                }
                guard !values.isEmpty else { continue }
                let key = role.isAlert || role.isTitleBlock ? colorKey(role) : role == .checkedMarker ? "task-checked" : "task-unchecked"
                entries.append("    \(key): (\(values.joined(separator: ", "))),")
            }
            guard !entries.isEmpty else { return }
            lines.append("  state(\"\(TypstThemeProjector.elementsState)\", (:)).update((")
            lines += entries
            lines.append("  ))")
        }

        /// The box of an alert. Its foreground colors the bar unless the theme draws the bar itself.
        func alertBox(_ style: ResolvedRoleStyle) -> [String] {
            var result = style.surface == nil ? [] : ["fill: c.\(fillKey(style.role))"]
            if style.surface != nil || style.box.paddingInline != nil || style.box.paddingBlock != nil {
                let x = style.box.paddingInline.map(pt) ?? "10pt"
                let y = style.box.paddingBlock.map(pt) ?? (style.surface == nil ? "4pt" : "8pt")
                result.append("inset: (x: \(x), y: \(y))")
            }
            var sides = strokes(style.box, role: style.role)
            if style.box.borderStart == nil, style.foreground != nil {
                sides.append("left: 2pt + c.\(colorKey(style.role))")
            }
            if !sides.isEmpty {
                result.append("stroke: (\(sides.joined(separator: ", ")))")
            } else if style.box.borderStart != nil {
                result.append("stroke: none")
            }
            if let radius = style.box.radius { result.append("radius: \(pt(radius))") }
            return result
        }

        /// Link, strong and emphasis: text and decoration.
        mutating func inline(_ role: DocumentStyleRole, selector: String, light: ResolvedThemeMode) {
            let style = light.style(for: role)
            var text = textArguments(style, role: role)
            if style.foreground != nil { text.append("fill: c.\(colorKey(role))") }
            if !text.isEmpty { lines.append("  show \(selector): set text(\(text.joined(separator: ", ")))") }
            if role == .emphasis && style.text.slant == .normal {
                lines.append("  show \(selector): it => text(style: \"normal\", it.body)")
            }
            if style.text.decoration == .underline && role != .strikethrough {
                lines.append("  show \(selector): underline")
            }
            if style.text.decoration == .lineThrough && role != .strikethrough {
                lines.append("  show \(selector): strike")
            }
        }

        mutating func lists(_ light: ResolvedThemeMode) {
            let item = light.style(for: .listItem)
            for (listRole, markerRole, function) in [
                (DocumentStyleRole.unorderedList, DocumentStyleRole.unorderedMarker, "list"),
                (.orderedList, .orderedMarker, "enum"),
            ] {
                let list = light.style(for: listRole)
                let marker = light.style(for: markerRole)
                var arguments: [String] = []
                if let indent = list.layout.indent {
                    // The theme's indent includes the marker and the gap
                    // after it, about 13.5 pt; Typst's indent comes before
                    // the marker.
                    arguments.append("indent: \(number(max(indent.points - 13.5, 0)))pt")
                }
                // As between paragraphs, Typst's `spacing` replaces the gap between two lines.
                if let spacing = item.layout.itemSpacing {
                    let gap = item.layout.leading ?? light.style(for: .paragraph).layout.leading ?? light.leading
                    arguments.append("spacing: \(em(leading(gap))) + \(pt(spacing))")
                }
                var markerText: [String] = []
                if let font = marker.font { markerText.append("font: \(fontList(font, role: markerRole))") }
                if let size = marker.size { markerText.append("size: \(pt(size))") }
                if let weight = marker.text.weight { markerText.append("weight: \(self.weight(weight))") }
                if marker.foreground != nil { markerText.append("fill: c.\(colorKey(markerRole))") }
                let kind = marker.marker ?? (function == "list" ? .disc : .decimal)
                if function == "list" {
                    let symbol = bullet(kind)
                    if markerText.isEmpty {
                        if kind != .disc { arguments.append("marker: [\(symbol)]") }
                    } else {
                        arguments.append("marker: text(\(markerText.joined(separator: ", ")))[\(symbol)]")
                    }
                } else {
                    func numbers(_ end: Character) -> String {
                        let pattern = numbering(kind, end: end)
                        if markerText.isEmpty { return pattern }
                        let number = pattern.hasPrefix("\"") ? "numbering(\(pattern), n)" : "(\(pattern))(n)"
                        return "n => text(\(markerText.joined(separator: ", ")))[#\(number)]"
                    }
                    if !markerText.isEmpty || kind != .decimal {
                        arguments.append("numbering: \(numbers("."))")
                        // A writer that keeps the `1.` or `1)` of the source names the pattern on the list
                        // itself, where a set rule can't reach it.
                        for end: Character in [".", ")"] {
                            lines.append(
                                "  show enum.where(numbering: \"1\(end)\"): it => enum(numbering: \(numbers(end)), "
                                    + "start: it.start, tight: it.tight, ..it.children)")
                        }
                    }
                }
                if !arguments.isEmpty { lines.append("  set \(function)(\(arguments.joined(separator: ", ")))") }
                var block: [String] = []
                if let before = list.layout.before { block.append("above: \(pt(before))") }
                if let after = list.layout.after { block.append("below: \(pt(after))") }
                if !block.isEmpty { lines.append("  show \(function): set block(\(block.joined(separator: ", ")))") }
            }
            var itemText = textArguments(item, role: .listItem)
            if item.foreground != nil { itemText.append("fill: c.\(colorKey(.listItem))") }
            if !itemText.isEmpty {
                // Typst lays the items out inside the list, so a rule for `list.item` never runs.
                lines.append("  show list: set text(\(itemText.joined(separator: ", ")))")
                lines.append("  show enum: set text(\(itemText.joined(separator: ", ")))")
            }
            lineHeight(item, selector: "list")
            lineHeight(item, selector: "enum")
        }

        /// The arguments that draw the box of a block: background, padding, borders and corners. What the
        /// theme doesn't set keeps the module's default, which is 8 pt of padding and 3 pt corners for a
        /// box that shows and nothing for one that doesn't.
        func box(_ style: ResolvedRoleStyle) -> [String] {
            let shows = style.surface != nil || style.box.hasLine
            let fill = style.surface == nil ? [] : ["fill: c.\(fillKey(style.role))"]
            return fill + box(
                style, inset: shows ? ("8pt", "8pt") : ("0pt", "0pt"), radius: style.surface == nil ? nil : "3pt")
        }

        func box(_ style: ResolvedRoleStyle, inset: (x: String, y: String), radius: String?) -> [String] {
            let own = style.role == .quote ? " - 1em" : ""
            let x = style.box.paddingInline.map { pt($0) + own } ?? inset.x
            let y = style.box.paddingBlock.map(pt) ?? inset.y
            var result = [x == y ? "inset: \(x)" : "inset: (x: \(x), y: \(y))"]
            if let stroke = stroke(style.box, role: style.role) { result.append(stroke) }
            if let radius = style.box.radius.map(pt) ?? radius { result.append("radius: \(radius)") }
            return result
        }

        /// The lines of a box. Typst has no names for start and end here, so start is left.
        func stroke(_ box: ResolvedRoleBox, role: DocumentStyleRole) -> String? {
            let sides = strokes(box, role: role)
            return sides.isEmpty ? nil : "stroke: (\(sides.joined(separator: ", ")))"
        }

        func strokes(_ box: ResolvedRoleBox, role: DocumentStyleRole) -> [String] {
            borders(box).compactMap { side, border -> String? in
                guard case .line(let width, _, let style) = border else { return nil }
                let color = "c.\(borderKey(role, side))"
                return style == .solid
                    ? "\(side): \(pt(width)) + \(color)"
                    : "\(side): (paint: \(color), thickness: \(pt(width)), dash: \"\(style.rawValue)\")"
            }
        }

        func borders(_ box: ResolvedRoleBox) -> [(String, ResolvedBorder?)] {
            [("top", box.borderTop), ("right", box.borderEnd), ("bottom", box.borderBottom), ("left", box.borderStart)]
        }

        func borderKey(_ role: DocumentStyleRole, _ side: String) -> String { "\(colorKey(role))-border-\(side)" }

        /// The padding of header and body cells, which Typst sets on the table. 5 pt is Typst's default.
        func cellInset(header: ResolvedRoleBox, body: ResolvedRoleBox) -> String? {
            guard !header.isEmpty || !body.isEmpty else { return nil }
            func inset(_ box: ResolvedRoleBox) -> String {
                "(x: \(box.paddingInline.map(pt) ?? "5pt"), y: \(box.paddingBlock.map(pt) ?? "5pt"))"
            }
            return "inset: (_, y) => if y == 0 { \(inset(header)) } else { \(inset(body)) }"
        }

        /// Font, size, weight and slant of a role.
        mutating func textArguments(_ style: ResolvedRoleStyle, role: DocumentStyleRole) -> [String] {
            var result: [String] = []
            if let font = style.font { result.append("font: \(fontList(font, role: role))") }
            if let size = style.size { result.append("size: \(pt(size))") }
            if let weight = style.text.weight, !(role == .strong && weight == .bolder) {
                result.append("weight: \(self.weight(weight))")
            }
            // `emph` toggles italic, so setting italic on it would turn it
            // upright again; an upright emphasis is written by `inline`.
            if let slant = style.text.slant, role != .emphasis { result.append("style: \"\(slant.rawValue)\"") }
            return result
        }

        /// The family if it's available, then the fallbacks, as a Typst
        /// array.
        mutating func fontList(_ font: ResolvedFont, role: DocumentStyleRole) -> String {
            var names: [String] = []
            if font.isSystem {
                // Typst has no interface font: the generic fallbacks stand in.
            } else if isAvailable(font.family) {
                names.append(font.family)
            } else {
                if !missing.contains(font.family) { missing.append(font.family) }
                for mode in ThemeMode.allCases
                where !diagnostics.contains(where: { $0.role == role && $0.mode == mode && $0.issue == .fontFallback })
                {
                    diagnostics.append(
                        ThemeDiagnostic(
                            .fontFallback, role: role, mode: mode,
                            detail: "\(font.family) isn’t available; \(font.generic.rawValue) is used."))
                }
            }
            for name in options.fallbacks[font.generic] ?? [] where !names.contains(name) { names.append(name) }
            for name in names where !families.contains(name) { families.append(name) }
            return "(" + names.map { "\"\($0)\"" }.joined(separator: ", ") + (names.count == 1 ? ",)" : ")")
        }

        func isAvailable(_ family: String) -> Bool {
            guard let available = options.availableFamilies else { return true }
            return available.contains { $0.caseInsensitiveCompare(family) == .orderedSame }
        }

        /// The colors of a mode, by name.
        func colors(_ mode: ResolvedThemeMode) -> [(String, String)] {
            var result: [(String, String)] = [
                ("paper", rgb(mode.paper)), ("ink", rgb(mode.ink)), ("accent", rgb(mode.accent)),
                ("muted", rgb(mode.muted)), ("rule", rgb(mode.rule)), ("code", rgb(mode.code)),
            ]
            for style in mode.styles
            where style.role != .paper && !style.role.isPageFurniture && !style.role.isDiagramPart {
                if let foreground = style.foreground { result.append((colorKey(style.role), rgb(foreground))) }
                switch style.surface {
                case .solid(let fill)?: result.append((fillKey(style.role), rgb(fill)))
                case .linear(let a, let b, let degrees)?:
                    result.append(
                        (fillKey(style.role), "gradient.linear(\(rgb(a)), \(rgb(b)), angle: \(number(degrees))deg)"))
                case nil: break
                }
                for (side, border) in borders(style.box) {
                    if case .line(_, let color, _)? = border {
                        result.append((borderKey(style.role, side), rgb(color)))
                    }
                }
            }
            return result
        }

        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }

        func key(_ mode: ThemeMode) -> String { mode == .light ? "light" : "dark" }

        func colorKey(_ role: DocumentStyleRole) -> String {
            switch role {
            case .paper: "paper"
            case .body: "body"
            case .h1, .h2, .h3, .h4, .h5, .h6: "heading-\(role.headingLevel ?? 1)"
            default: role.rawValue.replacingOccurrences(of: ".", with: "-")
            }
        }

        /// Typst finds the words of code itself and colors them with a TextMate theme.
        mutating func codeTokens(_ light: ResolvedThemeMode) {
            let styles = DocumentStyleRole.allCases.filter(\.isCodeToken).map { light.style(for: $0) }
            guard styles.contains(where: { $0.foreground != nil || !$0.text.properties.isEmpty }) else { return }
            // Text in the theme's own color keeps that of the document, and no role has this one.
            let plain = "#000001"
            func entry(_ scopes: String, _ color: String, _ style: String) -> String {
                "    \"<dict><key>scope</key><string>\(scopes)</string><key>settings</key><dict><key>foreground</key><string>\" + \(color)"
                    + " + \"</string><key>fontStyle</key><string>\(style)</string></dict></dict>\","
            }
            lines.append("  set raw(theme: bytes((")
            lines.append(
                "    \"<?xml version=\\\"1.0\\\" encoding=\\\"UTF-8\\\"?><plist version=\\\"1.0\\\"><dict><key>name</key><string>theme</string><key>settings</key><array>\",")
            lines.append(
                "    \"<dict><key>settings</key><dict><key>foreground</key><string>\(plain)</string></dict></dict>\",")
            for style in styles {
                guard let scopes = Self.codeScopes[style.role] else { continue }
                var traits: [String] = []
                if let weight = style.text.weight, ![.normal, .medium].contains(weight) { traits.append("bold") }
                if style.text.slant == .italic { traits.append("italic") }
                let color = style.foreground == nil ? "\"\(plain)\"" : "c.\(colorKey(style.role)).to-hex()"
                lines.append(entry(scopes, color, traits.joined(separator: " ")))
            }
            lines.append(entry("keyword.operator", "\"\(plain)\"", ""))
            lines.append("    \"</array></dict></plist>\",")
            lines.append("  ).join()))")
        }

        /// The names that syntax definitions give the words of each role. The word operators of some
        /// languages are keywords, signs such as `+` are not.
        static let codeScopes: [DocumentStyleRole: String] = [
            .codeKeyword:
                "keyword, storage, variable.language, keyword.operator.logical.python, keyword.operator.logical.sql, keyword.operator.word",
            .codeString: "string",
            .codeNumber: "constant.numeric, constant.language, constant.character",
            .codeComment: "comment",
            .codeName:
                "entity.name, support.function, support.type, support.class, variable.function, entity.other.attribute-name",
        ]

        func fillKey(_ role: DocumentStyleRole) -> String { colorKey(role) + "-fill" }

        func rgb(_ color: ThemeColorValue) -> String { "rgb(\"\(color.hex)\")" }

        func pt(_ length: ThemeLength) -> String { number(length.points) + "pt" }

        func em(_ value: Double) -> String { number(value) + "em" }

        /// Typst leading is the gap between lines: the line height less
        /// the cap height of about 0.7 em.
        func leading(_ ratio: Double) -> Double { max(ratio - 0.7, 0.1) }

        func weight(_ weight: StyleFontWeight) -> String {
            switch weight {
            case .normal: "\"regular\""
            case .medium: "\"medium\""
            case .semibold: "\"semibold\""
            case .bold, .bolder: "\"bold\""
            }
        }

        func bullet(_ kind: StyleMarkerKind) -> String {
            switch kind {
            case .circle: "◦"
            case .square: "▪"
            default: "•"
            }
        }

        func numbering(_ kind: StyleMarkerKind, end: Character) -> String {
            switch kind {
            case .lowerAlpha: "\"a\(end)\""
            case .upperAlpha: "\"A\(end)\""
            case .lowerRoman: "\"i\(end)\""
            case .upperRoman: "\"I\(end)\""
            case .decimalLeadingZero: "n => (if n < 10 { \"0\" } else { \"\" }) + str(n) + \"\(end)\""
            default: "\"1\(end)\""
            }
        }
    }

    static func number(_ value: Double) -> String {
        let rounded = (value * 1000).rounded() / 1000
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
}
