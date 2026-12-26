import Foundation

/// Turns a theme into a style sheet for HTML, such as a preview or an HTML
/// export. Rules apply inside `scope`, an element that holds the document.
/// Every value comes from the resolved theme; there is no way to pass CSS
/// in.
public enum CSSThemeProjector {
    /// A style sheet of a theme in one mode.
    public static func stylesheet(for theme: ResolvedTheme, mode: ThemeMode, scope: String = "main") -> String {
        ([title(of: theme)] + rules(for: theme, mode: mode, scope: scope, in: .page)).joined(separator: "\n") + "\n"
    }

    /// A style sheet of a theme for the content documents of an e-book.
    ///
    /// It differs from ``stylesheet(for:mode:scope:)`` where a reading system
    /// is in charge:
    ///
    /// - Lengths are relative to the reader's font size (`rem`, 16 px each),
    ///   so the text and its spacing grow together. Only lines keep `px`.
    /// - The page decides the line length. Figures never get wider than it.
    /// - Both modes are in one sheet. The dark one applies when the reading
    ///   system reports a dark color scheme.
    ///
    /// Fonts are named, not included; without them the generic family shows.
    ///
    /// - Parameter scope: The element that holds the document.
    public static func epubStylesheet(for theme: ResolvedTheme, scope: String = "body") -> String {
        let light = rules(for: theme, mode: .light, scope: scope, in: .book)
        // Both modes set the same properties, so the dark part needs only the rules that differ.
        let same = Set(light)
        let dark = rules(for: theme, mode: .dark, scope: scope, in: .book).filter { !same.contains($0) }
        return
            ([title(of: theme)] + light + ["@media (prefers-color-scheme: dark) {"] + dark.map { "  " + $0 } + ["}"])
            .joined(separator: "\n") + "\n"
    }

    /// Where the style sheet is read.
    enum Medium {
        /// A page the host lays out, in the theme's own units.
        case page
        /// An e-book, whose reading system owns the page and the font size.
        case book

        func length(_ length: ThemeLength) -> String {
            guard self == .book, length.unit == .px else { return CSSThemeProjector.length(length) }
            return number(length.value / 16) + "rem"
        }
    }

    private static func title(of theme: ResolvedTheme) -> String {
        "/* Theme “\(theme.name.replacingOccurrences(of: "*/", with: ""))”. */"
    }

    private static func rules(for theme: ResolvedTheme, mode: ThemeMode, scope: String, in medium: Medium) -> [String] {
        let chosen = theme.mode(mode)
        var rules: [String] = []
        func length(_ length: ThemeLength) -> String { medium.length(length) }
        func text(_ style: ResolvedRoleStyle, marker: Bool = false) -> [String] {
            self.text(style, marker: marker, in: medium)
        }
        func box(_ box: ResolvedRoleBox) -> [String] { self.box(box, in: medium) }
        func rule(_ selector: String, _ declarations: [String]) {
            guard !declarations.isEmpty else { return }
            rules.append("\(selector) { \(declarations.joined(separator: " ")) }")
        }
        let body = chosen.style(for: .body)
        rule(
            ":root",
            [
                "color-scheme: \(mode == .light ? "light" : "dark");", "background-color: \(chosen.paper.hex);",
                "color: \((body.foreground ?? chosen.ink).hex);", "--theme-accent: \(chosen.accent.hex);",
                "--theme-muted: \(chosen.muted.hex);", "--theme-rule: \(chosen.rule.hex);",
                "--theme-code: \(chosen.code.hex);",
            ] + chosen.palette.enumerated().map { "--theme-palette-\($0.offset + 1): \($0.element.hex);" })
        rule(
            scope,
            (medium == .page ? ["max-width: \(length(chosen.measure));"] : [])
                + ["line-height: \(number(chosen.leading));"] + text(body))
        for role in DocumentStyleRole.allCases
        where role != .paper && role != .body && !role.isPageFurniture && !role.isDiagramPart {
            let style = chosen.style(for: role)
            let layout = style.layout
            if role.isList {
                var declarations: [String] = []
                if let indent = layout.indent { declarations.append("padding-inline-start: \(length(indent));") }
                if let before = layout.before { declarations.append("margin-block-start: \(length(before));") }
                if let after = layout.after { declarations.append("margin-block-end: \(length(after));") }
                rule("\(scope) \(role == .orderedList ? "ol" : "ul")", declarations)
                continue
            }
            if role.isMarker {
                let ordered = role == .orderedMarker
                let item = "\(scope) \(ordered ? "ol" : "ul") > li"
                let list = chosen.style(for: ordered ? .orderedList : .unorderedList)
                rule(
                    item,
                    [
                        "list-style-type: \((style.marker ?? (ordered ? .decimal : .disc)).rawValue);",
                        "list-style-position: \((list.layout.markerPosition ?? .outside).rawValue);",
                    ])
                rule(item + "::marker", text(style, marker: true))
                continue
            }
            if role.isTaskMarker {
                let state = role == .checkedMarker ? ":checked" : ":not(:checked)"
                var declarations: [String] = []
                if let foreground = style.foreground { declarations.append("accent-color: \(foreground.hex);") }
                if let size = style.size {
                    declarations.append("width: \(length(size));")
                    declarations.append("height: \(length(size));")
                }
                rule("\(scope) .task-list-item-checkbox\(state)", declarations)
                continue
            }
            if let kind = role.alertKind {
                let alert = "\(scope) .markdown-alert-\(kind)"
                var declarations = text(style).filter { !$0.hasPrefix("color:") }
                if let foreground = style.foreground {
                    declarations.append("border-inline-start-color: \(foreground.hex);")
                    rule(alert + " .markdown-alert-title", ["color: \(foreground.hex);"])
                }
                if let before = layout.before { declarations.append("margin-block-start: \(length(before));") }
                if let after = layout.after { declarations.append("margin-block-end: \(length(after));") }
                if case .solid(let fill)? = style.surface { declarations.append("background: \(fill.hex);") }
                if case .linear(let a, let b, let degrees)? = style.surface {
                    var angle = (90 + degrees).truncatingRemainder(dividingBy: 360)
                    if angle < 0 { angle += 360 }
                    declarations.append("background: linear-gradient(\(number(angle))deg, \(a.hex) 0%, \(b.hex) 100%);")
                }
                rule(alert, declarations + box(style.box))
                continue
            }
            // Rules and tables use their foreground for lines, not text.
            let lines = role == .thematicBreak || role == .table
            var declarations = lines ? [] : text(style)
            if lines, let foreground = style.foreground {
                declarations.append("border-color: \(foreground.hex);")
                if role == .table { declarations.append("--theme-rule: \(foreground.hex);") }
            }
            if let measure = layout.measure {
                // A reading system without `min()` skips the line and keeps the writer's own limit.
                let narrows = medium == .book && role.isFigure
                declarations.append("max-width: \(narrows ? "min(100%, \(length(measure)))" : length(measure));")
            }
            if role.isFigure, layout.alignment == .center {
                declarations.append("margin-inline: auto;")
            }
            if role == .diagram, let palette = style.palette {
                declarations += palette.enumerated().map { "--theme-palette-\($0.offset + 1): \($0.element.hex);" }
            }
            if let alignment = layout.alignment { declarations.append("text-align: \(alignment.rawValue);") }
            if role == .contentsChapter || role == .contentsEntry {
                declarations += ["display: block;", "text-decoration-line: none;"]
                if style.foreground == nil { declarations.append("color: inherit;") }
                if style.text.weight == nil { declarations.append("font-weight: inherit;") }
            }
            if let indent = layout.firstLineIndent { declarations.append("text-indent: \(length(indent));") }
            if let before = layout.before { declarations.append("margin-block-start: \(length(before));") }
            if let after = layout.after { declarations.append("margin-block-end: \(length(after));") }
            if let leading = layout.leading {
                declarations.append("line-height: \(number(leading));")
            } else if role.isHeading {
                declarations.append("line-height: 1.2;")
            }
            switch style.surface {
            case .solid(let fill)?: declarations.append("background: \(fill.hex);")
            case .linear(let a, let b, let degrees)?:
                // 0 degrees runs left to right, which is 90deg in CSS.
                var angle = (90 + degrees).truncatingRemainder(dividingBy: 360)
                if angle < 0 { angle += 360 }
                declarations.append("background: linear-gradient(\(number(angle))deg, \(a.hex) 0%, \(b.hex) 100%);")
            case nil: break
            }
            declarations += box(style.box)
            // A figure's width limit includes its box.
            if role.isFigure, style.box.paddingInline != nil || style.box.hasLine {
                declarations.append("box-sizing: border-box;")
            }
            rule(selector(role, scope: scope), declarations)
            if role == .listItem, let spacing = layout.itemSpacing {
                rule("\(scope) li + li", ["margin-block-start: \(length(spacing));"])
            }
        }
        // The checkbox is the marker of a task, so the marker of the list must not show beside it.
        rule("\(scope) .contains-task-list > li.task-list-item", ["list-style-type: none;"])
        // The entries of the contents bring their own space, without markers.
        rule("\(scope) .contents :is(ol, ul)", ["list-style: none;", "margin-block: 0;", "padding-inline-start: 0;"])
        rule("\(scope) .contents li", ["list-style: none;", "margin-block: 0;"])
        if let indent = chosen.style(for: .contentsEntry).layout.indent {
            rule("\(scope) .contents :is(ol, ul) :is(ol, ul)", ["padding-inline-start: \(length(indent));"])
        }
        rule("\(scope) pre code", ["font: inherit;", "color: inherit;", "background: transparent;", "padding: 0;"])
        // The host draws the bar of a quote; the theme only colors it unless it draws its own.
        if chosen.style(for: .quote).box.borderStart == nil {
            rule("\(scope) blockquote", ["border-inline-start-color: \(chosen.accent.hex);"])
        }
        rule("\(scope) th, \(scope) td", ["border-bottom-color: var(--theme-rule);"])
        return rules
    }

    static func selector(_ role: DocumentStyleRole, scope: String) -> String {
        let element =
            switch role {
            case .paragraph: "p"
            case .h1: "h1"
            case .h2: "h2"
            case .h3: "h3"
            case .h4: "h4"
            case .h5: "h5"
            case .h6: "h6"
            case .link: "a"
            case .strong: "strong"
            case .emphasis: "em"
            case .quote: "blockquote"
            case .code: "pre"
            case .tableHeader: "th"
            case .listItem: "li"
            case .strikethrough: "del"
            case .inlineCode: ":not(pre) > code"
            case .thematicBreak: "hr"
            case .taskListItem: "li.task-list-item"
            case .table: "table"
            case .tableHeaderRow: "thead tr"
            case .tableBodyRow: "tbody tr"
            case .tableBodyCell: "td"
            case .image: "img"
            case .figureCaption: "figcaption"
            case .inlineMath: ".math.inline"
            case .displayMath: ".math.display"
            case .diagram: ".diagram"
            case .footnote: ".footnotes"
            case .footnoteReference: ".footnote-ref"
            case .rendererDiagnostic: ".renderer-diagnostic"
            case .unsupportedContent: ".unsupported-content"
            case .codeKeyword, .codeString, .codeNumber, .codeComment, .codeName: "pre .code-\(role.codeToken ?? "")"
            case .documentTitle, .documentSubtitle, .documentByline, .contentsTitle:
                "." + role.rawValue.replacingOccurrences(of: ".", with: "-")
            // The entries are links, so the class wins over the color of links.
            case .contentsChapter: ".contents a.contents-chapter"
            case .contentsEntry: ".contents a.contents-entry"
            default: ""
            }
        if role == .strikethrough { return "\(scope) del, \(scope) s" }
        // Block images only: an image alone in its paragraph or in a figure.
        // No child combinator right after the scope (hosts wrap blocks).
        // Inline images and formula images keep the
        // line box (vertical margins would open the line).
        if role == .image {
            return "\(scope) p > img:only-child:not(.math), \(scope) figure img:not(.math)"
        }
        return "\(scope) \(element)"
    }

    /// Padding, borders and corners, as far as the theme sets them.
    static func box(_ box: ResolvedRoleBox, in medium: Medium = .page) -> [String] {
        var result: [String] = []
        func length(_ length: ThemeLength) -> String { medium.length(length) }
        if let padding = box.paddingBlock { result.append("padding-block: \(length(padding));") }
        if let padding = box.paddingInline { result.append("padding-inline: \(length(padding));") }
        for (side, border) in [
            ("block-start", box.borderTop), ("inline-end", box.borderEnd), ("block-end", box.borderBottom),
            ("inline-start", box.borderStart),
        ] {
            switch border {
            case .zero?: result.append("border-\(side): 0;")
            case .line(let width, let color, let style)?:
                result.append("border-\(side): \(self.length(width)) \(style.rawValue) \(color.hex);")
            case nil: break
            }
        }
        if let radius = box.radius { result.append("border-radius: \(length(radius));") }
        return result
    }

    static func text(_ style: ResolvedRoleStyle, marker: Bool = false, in medium: Medium = .page) -> [String] {
        var result: [String] = []
        if let font = style.font { result.append("font-family: \(family(font));") }
        if let size = style.size { result.append("font-size: \(medium.length(size));") }
        if let weight = style.text.weight { result.append("font-weight: \(self.weight(weight));") }
        if let foreground = style.foreground { result.append("color: \(foreground.hex);") }
        if !marker {
            if let slant = style.text.slant { result.append("font-style: \(slant.rawValue);") }
            if let decoration = style.text.decoration { result.append("text-decoration-line: \(decoration.rawValue);") }
        }
        return result
    }

    static func family(_ font: ResolvedFont) -> String {
        if font.isSystem { return "system-ui, -apple-system, BlinkMacSystemFont, \(font.generic.rawValue)" }
        return "\(string(font.family)), \(font.generic.rawValue)"
    }

    /// A CSS string in single quotes that can't end early, also not inside a `style` element.
    package static func string(_ text: String) -> String {
        var result = "'"
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\", "'", "<": result += "\\\(String(scalar.value, radix: 16)) "
            case _ where scalar.value < 0x20 || scalar.value == 0x7F: result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "'"
    }

    static func weight(_ weight: StyleFontWeight) -> String {
        switch weight {
        case .normal: "400"
        case .medium: "500"
        case .semibold: "600"
        case .bold: "700"
        case .bolder: "bolder"
        }
    }

    static func length(_ length: ThemeLength) -> String { number(length.value) + length.unit.rawValue }

    static func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
}
