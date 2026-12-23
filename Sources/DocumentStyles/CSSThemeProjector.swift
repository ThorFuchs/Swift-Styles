import Foundation

/// Turns a theme into a style sheet for HTML, such as a preview or an HTML
/// export. Rules apply inside `scope`, an element that holds the document.
/// Every value comes from the resolved theme; there is no way to pass CSS
/// in.
public enum CSSThemeProjector {
    /// A style sheet of a theme in one mode.
    public static func stylesheet(for theme: ResolvedTheme, mode: ThemeMode, scope: String = "main") -> String {
        let chosen = theme.mode(mode)
        var rules: [String] = ["/* Theme “\(theme.name.replacingOccurrences(of: "*/", with: ""))”. */"]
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
            ["max-width: \(length(chosen.measure));", "line-height: \(number(chosen.leading));"] + text(body))
        for role in DocumentStyleRole.allCases
        where role != .paper && role != .body && !role.isPageFurniture {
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
            if let measure = layout.measure { declarations.append("max-width: \(length(measure));") }
            if role.isFigure, layout.alignment == .center {
                declarations.append("margin-inline: auto;")
            }
            if role == .diagram, let palette = style.palette {
                declarations += palette.enumerated().map { "--theme-palette-\($0.offset + 1): \($0.element.hex);" }
            }
            if let alignment = layout.alignment { declarations.append("text-align: \(alignment.rawValue);") }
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
        rule("\(scope) pre code", ["font: inherit;", "color: inherit;", "background: transparent;", "padding: 0;"])
        // The host draws the bar of a quote; the theme only colors it unless it draws its own.
        if chosen.style(for: .quote).box.borderStart == nil {
            rule("\(scope) blockquote", ["border-inline-start-color: \(chosen.accent.hex);"])
        }
        rule("\(scope) th, \(scope) td", ["border-bottom-color: var(--theme-rule);"])
        return rules.joined(separator: "\n") + "\n"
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
    static func box(_ box: ResolvedRoleBox) -> [String] {
        var result: [String] = []
        if let padding = box.paddingBlock { result.append("padding-block: \(length(padding));") }
        if let padding = box.paddingInline { result.append("padding-inline: \(length(padding));") }
        for (side, border) in [
            ("block-start", box.borderTop), ("inline-end", box.borderEnd), ("block-end", box.borderBottom),
            ("inline-start", box.borderStart),
        ] {
            switch border {
            case .zero?: result.append("border-\(side): 0;")
            case .line(let width, let color, let style)?:
                result.append("border-\(side): \(length(width)) \(style.rawValue) \(color.hex);")
            case nil: break
            }
        }
        if let radius = box.radius { result.append("border-radius: \(length(radius));") }
        return result
    }

    static func text(_ style: ResolvedRoleStyle, marker: Bool = false) -> [String] {
        var result: [String] = []
        if let font = style.font { result.append("font-family: \(family(font));") }
        if let size = style.size { result.append("font-size: \(length(size));") }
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
        let name = font.family.replacingOccurrences(of: "'", with: "")
        return "'\(name)', \(font.generic.rawValue)"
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
