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
public enum TypstThemeProjector {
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
            var quoteBlock = ["width: 100%", "inset: (x: 12pt, y: 8pt)"]
            if quote.surface != nil { quoteBlock.insert("fill: c.\(fillKey(.quote))", at: 0) }
            if let before = quote.layout.before { quoteBlock.append("above: \(pt(before))") }
            if let after = quote.layout.after { quoteBlock.append("below: \(pt(after))") }
            if quote.surface != nil || quote.layout.before != nil || quote.layout.after != nil {
                lines.append("  show \(quoteSelector): it => block(\(quoteBlock.joined(separator: ", ")), it)")
            }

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
            if code.surface != nil {
                lines.append(
                    "  show raw.where(block: true): it => block(fill: c.\(fillKey(.code)), inset: 8pt, radius: 3pt, "
                        + "width: 100%, it)")
            }

            // Inline code: text and a background box.
            let inlineCode = light.style(for: .inlineCode)
            var inlineCodeText = textArguments(inlineCode, role: .inlineCode)
            if inlineCode.foreground != nil { inlineCodeText.append("fill: c.\(colorKey(.inlineCode))") }
            if !inlineCodeText.isEmpty {
                lines.append("  show raw.where(block: false): set text(\(inlineCodeText.joined(separator: ", ")))")
            }
            if inlineCode.surface != nil {
                lines.append(
                    "  show raw.where(block: false): it => box(fill: c.\(fillKey(.inlineCode)), "
                        + "inset: (x: 2pt), outset: (y: 2pt), radius: 2pt, it)")
            }
            inline(.strikethrough, selector: "strike", light: light)

            // Thematic breaks: the full-width lines Swift-MD writes.
            let rule = light.style(for: .thematicBreak)
            if rule.foreground != nil {
                lines.append(
                    "  show line.where(length: 100%): set line(stroke: 0.5pt + c.\(colorKey(.thematicBreak)))")
            }

            // Tables: rules, row backgrounds, header and body cells.
            let tableStyle = light.style(for: .table)
            let header = light.style(for: .tableHeader)
            let headerRow = light.style(for: .tableHeaderRow)
            let bodyRow = light.style(for: .tableBodyRow)
            let lineKey = tableStyle.foreground != nil ? colorKey(.table) : "rule"
            var table = ["stroke: 0.5pt + c.\(lineKey)"]
            let headerFill: String? =
                header.surface != nil
                ? "c.\(fillKey(.tableHeader))" : headerRow.surface != nil ? "c.\(fillKey(.tableHeaderRow))" : nil
            let bodyFill = bodyRow.surface != nil ? "c.\(fillKey(.tableBodyRow))" : nil
            switch (headerFill, bodyFill) {
            case (let head?, let body?): table.append("fill: (_, y) => if y == 0 { \(head) } else { \(body) }")
            case (let head?, nil): table.append("fill: (_, y) => if y == 0 { \(head) }")
            case (nil, let body?): table.append("fill: (_, y) => if y > 0 { \(body) }")
            case (nil, nil): break
            }
            lines.append("  set table(\(table.joined(separator: ", ")))")
            var tableBlock: [String] = []
            if let before = tableStyle.layout.before { tableBlock.append("above: \(pt(before))") }
            if let after = tableStyle.layout.after { tableBlock.append("below: \(pt(after))") }
            if !tableBlock.isEmpty {
                lines.append("  show table: set block(\(tableBlock.joined(separator: ", ")))")
            }
            var headerText = textArguments(header, role: .tableHeader)
            if header.text.weight == nil { headerText.append("weight: \"bold\"") }
            if header.foreground != nil { headerText.append("fill: c.\(colorKey(.tableHeader))") }
            lines.append("  show table.cell.where(y: 0): set text(\(headerText.joined(separator: ", ")))")
            let cell = light.style(for: .tableBodyCell)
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
            let reference = light.style(for: .footnoteReference)
            var referenceText = textArguments(reference, role: .footnoteReference)
            if reference.foreground != nil { referenceText.append("fill: c.\(colorKey(.footnoteReference))") }
            if !referenceText.isEmpty {
                lines.append("  show footnote: set text(\(referenceText.joined(separator: ", ")))")
            }

            lists(light)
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
                if style.surface != nil {
                    lines.append(
                        "  show \(selector): it => block(fill: c.\(fillKey(role)), inset: 8pt, radius: 3pt, it)")
                }
            }
            let caption = light.style(for: .figureCaption)
            var text = textArguments(caption, role: .figureCaption)
            if caption.foreground != nil { text.append("fill: c.\(colorKey(.figureCaption))") }
            if !text.isEmpty { lines.append("  show figure.caption: set text(\(text.joined(separator: ", ")))") }
            if let alignment = caption.layout.alignment, alignment != .center {
                lines.append("  show figure.caption: set align(\(alignment == .end ? "end" : "start"))")
            }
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
            if style.text.decoration == .underline { lines.append("  show \(selector): underline") }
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
                if let spacing = item.layout.itemSpacing { arguments.append("spacing: \(pt(spacing))") }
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
                    let pattern = numbering(kind)
                    if markerText.isEmpty {
                        if kind != .decimal { arguments.append("numbering: \(pattern)") }
                    } else {
                        let number = pattern.hasPrefix("\"") ? "numbering(\(pattern), n)" : "(\(pattern))(n)"
                        arguments.append("numbering: n => text(\(markerText.joined(separator: ", ")))[#\(number)]")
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
                lines.append("  show list.item: set text(\(itemText.joined(separator: ", ")))")
                lines.append("  show enum.item: set text(\(itemText.joined(separator: ", ")))")
            }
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
            for style in mode.styles where style.role != .paper && !style.role.isPageFurniture {
                if let foreground = style.foreground { result.append((colorKey(style.role), rgb(foreground))) }
                switch style.surface {
                case .solid(let fill)?: result.append((fillKey(style.role), rgb(fill)))
                case .linear(let a, let b, let degrees)?:
                    result.append(
                        (fillKey(style.role), "gradient.linear(\(rgb(a)), \(rgb(b)), angle: \(number(degrees))deg)"))
                case nil: break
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

        func numbering(_ kind: StyleMarkerKind) -> String {
            switch kind {
            case .lowerAlpha: "\"a.\""
            case .upperAlpha: "\"A.\""
            case .lowerRoman: "\"i.\""
            case .upperRoman: "\"I.\""
            case .decimalLeadingZero: "n => (if n < 10 { \"0\" } else { \"\" }) + str(n) + \".\""
            default: "\"1.\""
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
