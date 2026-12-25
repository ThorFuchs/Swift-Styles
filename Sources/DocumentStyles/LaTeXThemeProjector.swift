// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A theme as a LaTeX package.
public struct LaTeXThemePackage: Equatable, Sendable {
    /// The package's source, a `.sty` file.
    public let source: String
    /// The families the package names. LaTeX looks for them when it runs and
    /// uses its own serif, sans-serif or monospaced font for one it doesn't
    /// find.
    public let families: [String]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a theme into a LaTeX package for LuaLaTeX:
///
/// ```latex
/// \documentclass{article}
/// \usepackage{theme}
/// \docthemesetup{mode=dark}
/// \begin{document}
/// \section{Basics}
/// ```
///
/// The package styles LaTeX's own text, headings, lists, quotes, `verbatim`,
/// links and footnotes. LaTeX has no alerts, task boxes or inline code, so the
/// package defines commands of its own for them; see `Docs/LaTeXElements.md`.
/// Paper size and margins come from the class or from the package of a page
/// style, which is loaded after this one.
public enum LaTeXThemeProjector {
    /// The lines that load a package `name` from the same folder. They belong
    /// in the preamble, after the other packages of the document and before
    /// the package of a page style.
    public static func importLines(name: String = "theme", mode: ThemeMode = .light) -> String {
        "\\usepackage{\(name)}\n" + (mode == .dark ? "\\docthemesetup{mode=dark}\n" : "")
    }

    /// The package of a theme.
    ///
    /// - Parameter firstHeading: The sectioning command of level 1 headings.
    ///   With `.section`, level 6 is `\subsubparagraph`, which the package
    ///   defines.
    public static func package(
        for theme: ResolvedTheme, name: String = "theme", firstHeading: LaTeXPageProjector.FirstHeading = .section,
        generator: String = "Swift-Styles"
    ) -> LaTeXThemePackage {
        var writer = Writer(theme: theme, name: name, firstHeading: firstHeading, generator: generator)
        return writer.write()
    }

    private struct Writer {
        let theme: ResolvedTheme
        let name: String
        let firstHeading: LaTeXPageProjector.FirstHeading
        let generator: String
        /// The families, each with the letter that stands for it in commands.
        var families: [String] = []
        var declarations: [String] = []
        var colors: [(name: String, light: ThemeColorValue, dark: ThemeColorValue)] = []
        var lines: [String] = []

        var light: ResolvedThemeMode { theme.light }
        /// The gap between paragraphs. Margins collapse in CSS; LaTeX has one
        /// value, so it is the larger one.
        var paragraphGap: Double {
            let layout = light.style(for: .paragraph).layout
            return max(layout.before?.points ?? 0, (layout.after ?? light.paragraphSpacing).points)
        }
        /// The line height of the text as a multiple of its size.
        var textLeading: Double { light.style(for: .paragraph).layout.leading ?? light.leading }
        var textSize: Double {
            (light.style(for: .paragraph).size ?? light.style(for: .body).size ?? ThemeLength(17)).points
        }

        mutating func write() -> LaTeXThemePackage {
            text()
            headings()
            titleBlock()
            contents()
            inlines()
            blocks()
            lists()
            table()
            figures()
            footnotes()
            let title = theme.name.filter { !$0.isNewline }
            var source = [
                "% Theme “\(title)”, revision \(theme.revision), made by \(generator.filter { !$0.isNewline }).",
                "% Applying a theme again replaces this file.",
                "\\NeedsTeXFormat{LaTeX2e}[2022/06/01]",
                "\\ProvidesPackage{\(name.filter { !$0.isNewline })}",
                LaTeXThemeProjector.helpers,
                "",
            ]
            for color in colors {
                source.append("\\doctheme@color{\(color.name)}{\(color.light.hex.dropFirst())}{\(color.dark.hex.dropFirst())}")
            }
            source += ["\\doctheme@mode{light}", ""] + declarations + lines + ["\\endinput"]
            return LaTeXThemePackage(
                source: source.joined(separator: "\n") + "\n", families: families,
                diagnostics: theme.diagnostics.filter { $0.issue != .fontFallback })
        }

        // MARK: Text

        mutating func text() {
            let body = light.style(for: .body)
            let paragraph = light.style(for: .paragraph)
            let paper = color("paper", light.paper, theme.dark.paper)
            lines.append("\\AtBeginDocument{\\pagecolor{\(paper)}}")
            define("base", "\\normalfont" + look(body, color: true, size: false))
            define("text", "\\doctheme@base" + look(paragraph, color: true, size: false))
            if let font = body.font { lines.append("{\\doctheme@font{\(letter(font))}\\xdef\\familydefault{\\f@family}}") }
            if let font = light.style(for: .code).font {
                lines.append("{\\doctheme@font{\(letter(font))}\\xdef\\ttdefault{\\f@family}}")
            }
            let ink = foreground(paragraph) ?? foreground(body) ?? color("ink", light.ink, theme.dark.ink)
            let gap = number(paragraphGap)
            lines += [
                "\\renewcommand\\doctheme@ratio{\(number(textLeading))}",
                "\\renewcommand\\normalsize{\\@setfontsize\\normalsize{\(bp(textSize))}{\(bp(textSize * textLeading))}%",
                "  \\abovedisplayskip\(gap)bp\\belowdisplayskip\(gap)bp\\abovedisplayshortskip\(gap)bp\\belowdisplayshortskip\(gap)bp}",
                "\\renewcommand\\normalcolor{\\color{\(ink)}}",
                "\\setlength\\parskip{\(gap)bp}",
                "\\AtBeginDocument{\(alignment(paragraph.layout.alignment ?? .start))"
                    + "\\parindent\(points(paragraph.layout.firstLineIndent) ?? "0bp")\\normalsize\\doctheme@text}",
            ]
        }

        /// The switches for a role's text: font, size, weight, slant, color.
        /// What the role doesn't set stays as around it.
        mutating func look(_ style: ResolvedRoleStyle, color: Bool, size: Bool = true, scale: Bool = true) -> String {
            var result = ""
            if let font = style.font { result += "\\doctheme@font{\(letter(font))}" }
            if let leading = style.layout.leading { result += "\\doctheme@lead{\(number(leading))}" }
            if size, let size = style.size { result += "\\doctheme@size{\(bp(size.points))}" }
            switch style.text.weight {
            case .normal?: result += "\\mdseries"
            case .medium?: result += "\\doctheme@medium"
            case .semibold?: result += "\\doctheme@semibold"
            case .bold?, .bolder?: result += "\\bfseries"
            case nil: break
            }
            switch style.text.slant {
            case .normal?: result += "\\upshape"
            case .italic?: result += "\\itshape"
            case nil: break
            }
            if color, let name = foreground(style) { result += "\\color{\(name)}" }
            return result
        }

        mutating func headings() {
            var commands = ["section", "subsection", "subsubsection", "paragraph", "subparagraph", "subsubparagraph"]
            if firstHeading == .chapter {
                commands = ["chapter"] + commands.dropLast()
            } else {
                lines += [
                    "\\newcounter{subsubparagraph}[subparagraph]",
                    "\\renewcommand\\thesubsubparagraph{\\thesubparagraph.\\arabic{subsubparagraph}}",
                    "\\titleclass{\\subsubparagraph}{straight}[\\subparagraph]",
                    "\\providecommand\\toclevel@subsubparagraph{6}",
                    "\\providecommand\\l@subsubparagraph{\\@dottedtocline{6}{12em}{6em}}",
                ]
            }
            for role in DocumentStyleRole.allCases {
                guard let level = role.headingLevel else { continue }
                var style = light.style(for: role)
                style.layout.leading = style.layout.leading ?? 1.2
                let command = commands[level - 1]
                let size = (style.size ?? light.style(for: .body).size ?? ThemeLength(17)).points
                let letter = ["i", "ii", "iii", "iv", "v", "vi"][level - 1]
                define("heading@\(letter)", "\\doctheme@base" + look(style, color: true) + "\\raggedright")
                // A paragraph brings its own gap, so only the rest is left for the heading.
                let before = max(style.layout.before?.points ?? size * 0.8, paragraphGap) - paragraphGap
                let after = (style.layout.after?.points ?? size * 0.4) - paragraphGap
                lines += [
                    "\\titleformat{\\\(command)}[hang]{\\doctheme@heading@\(letter)}{\\the\(command)}{.5em}{}",
                    "\\titlespacing*{\\\(command)}{0pt}{\(bp(before))}{\(bp(after))}",
                ]
            }
        }

        // MARK: Title block and contents

        func isSet(_ role: DocumentStyleRole) -> Bool { theme.assignedProperties[role]?.isEmpty == false }

        /// `\doctitle`, `\docsubtitle` and `\docbyline`. A theme that sets one of them also has them in `\maketitle`.
        mutating func titleBlock() {
            for (role, command) in [
                (DocumentStyleRole.documentTitle, "title"), (.documentSubtitle, "subtitle"), (.documentByline, "byline"),
            ] {
                line(role, command: "doc\(command)")
            }
            lines.append("\\providecommand\\subtitle[1]{\\gdef\\doctheme@subtitle{#1}}")
            guard [.documentTitle, .documentSubtitle, .documentByline].contains(where: isSet) else { return }
            // A class with a title page has no `\@maketitle`.
            lines.append(
                """
                \\@ifundefined{@maketitle}{%
                  \\renewcommand\\maketitle{%
                    \\begin{titlepage}\\null\\vfil\\doctheme@maketitle\\@thanks\\vfil\\null\\end{titlepage}%
                    \\setcounter{footnote}{0}}}{%
                  \\renewcommand\\@maketitle{\\newpage\\doctheme@maketitle}}
                """)
        }

        /// A command that sets its argument as a line with space around it.
        /// - Parameter gap: The space that whatever follows brings along.
        mutating func line(_ role: DocumentStyleRole, command: String, gap: Double? = nil) {
            let style = light.style(for: role)
            define(
                role.rawValue.replacingOccurrences(of: ".", with: ""),
                "\\doctheme@base" + look(style, color: true) + lineAlignment(style.layout.alignment ?? .start))
            // Every paragraph brings its own gap, so only the rest is left for the line.
            let before = max((style.layout.before?.points ?? 0) - paragraphGap, 0)
            let after = (style.layout.after?.points ?? 0) - (gap ?? paragraphGap)
            lines.append(
                "\\newcommand\\\(command)[1]{\\doctheme@line{\(bp(before))}{\(bp(after))}"
                    + "{\\doctheme@\(role.rawValue.replacingOccurrences(of: ".", with: ""))}{#1}}")
        }

        /// `\tableofcontents`. A role that the theme leaves alone keeps the look of the class.
        mutating func contents() {
            let entries = isSet(.contentsEntry) || isSet(.contentsChapter)
            if isSet(.contentsTitle) {
                // The entries below have no gap of a paragraph, only the space before the first one.
                let title = light.style(for: .contentsTitle).layout.after?.points ?? 0
                let first = light.style(for: .contentsChapter).layout.before?.points ?? 0
                line(.contentsTitle, command: "doctheme@contentsline", gap: entries ? min(title, first) : nil)
                let page = firstHeading == .chapter ? "\\if@openright\\cleardoublepage\\else\\clearpage\\fi" : ""
                lines.append(
                    "\\renewcommand\\tableofcontents{\(page)\\doctheme@contentsline{\\contentsname}\\@starttoc{toc}}")
            }
            guard entries else { return }
            lines.append("\\RequirePackage{titletoc}")
            var commands = ["section", "subsection", "subsubsection", "paragraph", "subparagraph", "subsubparagraph"]
            if firstHeading == .chapter { commands = ["chapter"] + commands.dropLast() }
            let step = light.style(for: .contentsEntry).layout.indent?.points ?? 0
            for (index, command) in commands.enumerated() {
                let role = index == 0 ? DocumentStyleRole.contentsChapter : .contentsEntry
                let style = light.style(for: role)
                let text = "\\parskip\\z@skip\\doctheme@base" + look(style, color: true)
                lines.append(
                    "\\titlecontents{\(command)}[\(bp(step * Double(index)))]"
                        + "{\\addvspace{\(bp(style.layout.before?.points ?? 0))}\(text)}"
                        + "{\\thecontentslabel\\hskip.5em}{}{\(index == 0 ? "\\hfill" : "\\titlerule*[.6em]{.}")\\contentspage}"
                        + "[\\addvspace{\(bp(style.layout.after?.points ?? 0))}]")
            }
        }

        // MARK: Inlines

        mutating func inlines() {
            for (role, command) in [(DocumentStyleRole.strong, "strong"), (.emphasis, "emph"), (.link, "link")] {
                let style = light.style(for: role)
                define(command, arguments: 1, "{\(look(style, color: true))\(decorated(style, "#1"))}")
            }
            let strike = light.style(for: .strikethrough)
            define("strike", arguments: 1, "{\(look(strike, color: true))\(decorated(strike, "#1"))}")

            let code = light.style(for: .inlineCode)
            let text = look(code, color: true)
            if code.surface != nil || code.box.hasLine {
                var keys = ["on line", "boxsep=0pt"]
                keys += surface(code) + borders(code)
                keys += padding(code, inline: 1.5, block: 1.5)
                keys.append(code.box.radius.map { corner($0) } ?? "rounded corners,arc=1.5bp")
                lines.append("\\newtcbox\\doctheme@codebox{doctheme,\(keys.joined(separator: ","))}")
                lines.append(
                    "\\DeclareRobustCommand\\doccode[1]{\\doctheme@smash{\\doctheme@codebox{\(text)#1}}}")
            } else {
                lines.append("\\DeclareRobustCommand\\doccode[1]{{\(text)#1}}")
            }
            // The words of a code block, for a writer that finds them.
            for role in DocumentStyleRole.allCases {
                guard let token = role.codeToken else { continue }
                lines.append("\\newcommand\\doccode\(token)[1]{{\(look(light.style(for: role), color: true))#1}}")
            }
            let math = light.style(for: .inlineMath)
            let formula = ResolvedRoleStyle(role: .inlineMath, foreground: math.foreground, size: math.size)
            lines.append("\\DeclareRobustCommand\\docmath[1]{{\(look(formula, color: true))\\(#1\\)}}")
        }

        func decorated(_ style: ResolvedRoleStyle, _ content: String) -> String {
            switch style.text.decoration {
            case .underline?: "\\underLine{\(content)}"
            case .lineThrough?: "\\strikeThrough{\(content)}"
            case StyleTextDecoration.none?, nil: content
            }
        }

        // MARK: Blocks

        mutating func blocks() {
            let quote = light.style(for: .quote)
            let bar = color("accent", light.accent, theme.dark.accent)
            define("quote", look(quote, color: true))
            lines += [
                "\\newtcolorbox{doctheme@quotebox}{doctheme block,breakable,before upper=\\doctheme@quote,"
                    + keys(quote, bar: bar, padding: (9, quote.surface == nil ? 0 : 6)) + "}",
                "\\renewenvironment{quote}{\\begin{doctheme@quotebox}}{\\end{doctheme@quotebox}}",
            ]

            for role in DocumentStyleRole.allCases {
                guard let kind = role.alertKind else { continue }
                let style = light.style(for: role)
                let title = foreground(style)
                define("alert@\(kind)", look(style, color: false))
                define("alerttitle@\(kind)", "\\bfseries" + (title.map { "\\color{\($0)}" } ?? ""))
                lines.append(
                    "\\newtcolorbox{doctheme@alertbox@\(kind)}{doctheme block,breakable,"
                        + "before upper=\\@nameuse{doctheme@alert@\(kind)},"
                        + keys(style, bar: title, padding: (9, style.surface == nil ? 0 : 6)) + "}")
            }

            let code = light.style(for: .code)
            define("code", "\\doctheme@base" + look(code, color: true))
            let shows = code.surface != nil || code.box.hasLine
            let layout = keys(code, bar: nil, padding: shows ? (9, 6) : (0, 0))
            lines += [
                "\\RecustomVerbatimEnvironment{verbatim}{Verbatim}{formatcom=\\doctheme@code,breaklines,"
                    + "breakanywhere,breaksymbolleft={},listparameters=\\setlength\\topsep{0pt}\\setlength\\partopsep{0pt}}",
                // Directly after a heading fancyvrb adds a \parskip, which would be an empty line in the box.
                "\\tcolorboxenvironment{verbatim}{doctheme block,breakable,before upper=\\global\\@nobreakfalse,\(layout)}",
            ]

            let rule = light.style(for: .thematicBreak)
            let before = max(rule.layout.before?.points ?? 0, paragraphGap)
            let after = max(rule.layout.after?.points ?? 0, paragraphGap) - paragraphGap
            let line = foreground(rule) ?? color("rule", light.rule, theme.dark.rule)
            lines.append(
                "\\newcommand\\docrule{\\par\\vskip\(bp(before))"
                    + "{\\color{\(line)}\\hrule height .5bp}\\vskip\(bp(after))\\relax}")
        }

        /// The keys of a box that stands between paragraphs.
        mutating func keys(
            _ style: ResolvedRoleStyle, bar: String?, padding: (inline: Double, block: Double)
        ) -> String {
            var bars: [String] = []
            var room = 0.0
            if style.box.borderStart == nil, let bar {
                bars.append("borderline west={2bp}{0pt}{\(bar)}")
                room = 2
            }
            var result = surface(style) + bars + borders(style)
            result += self.padding(style, inline: padding.inline, block: padding.block, start: room)
            if let radius = style.box.radius { result.append(corner(radius)) }
            return (result + skips(style)).joined(separator: ",")
        }

        /// The space around a box. The larger gap wins, as with margins in CSS.
        func skips(_ style: ResolvedRoleStyle) -> [String] {
            let before = max(style.layout.before?.points ?? paragraphGap, paragraphGap)
            let after = max(style.layout.after?.points ?? paragraphGap, paragraphGap)
            return ["before skip=\(bp(before))", "after skip=\(bp(after))"]
        }

        mutating func surface(_ style: ResolvedRoleStyle) -> [String] {
            guard let fill = fill(style) else { return ["interior hidden"] }
            guard fill.first != fill.second else { return ["colback=\(fill.first)"] }
            // 0 degrees runs left to right, clockwise in CSS and counterclockwise here.
            return ["interior style={left color=\(fill.first),right color=\(fill.second),shading angle=\(number(90 - fill.degrees))}"]
        }

        /// The colors of a background, the same twice if it is flat.
        mutating func fill(_ style: ResolvedRoleStyle) -> (first: String, second: String, degrees: Double)? {
            func stops(_ surface: ResolvedSurface?) -> (ThemeColorValue, ThemeColorValue, Double)? {
                switch surface {
                case .solid(let color)?: (color, color, 0)
                case .linear(let a, let b, let degrees)?: (a, b, degrees)
                case nil: nil
                }
            }
            guard let a = stops(style.surface), let b = stops(theme.dark.style(for: style.role).surface) else { return nil }
            let first = color("\(key(style.role))-fill", a.0, b.0)
            guard a.0 != a.1 || b.0 != b.1 else { return (first, first, 0) }
            return (first, color("\(key(style.role))-fill-end", a.1, b.1), a.2)
        }

        mutating func borders(_ style: ResolvedRoleStyle) -> [String] {
            let box = style.box
            let dark = theme.dark.style(for: style.role).box
            let sides = [
                ("north", box.borderTop, dark.borderTop), ("east", box.borderEnd, dark.borderEnd),
                ("south", box.borderBottom, dark.borderBottom), ("west", box.borderStart, dark.borderStart),
            ]
            func line(_ side: String, _ border: ResolvedBorder?, _ dark: ResolvedBorder?) -> String? {
                guard case .line(let width, let value, let pattern)? = border, case .line(_, let other, _)? = dark
                else { return nil }
                let name = color("\(key(style.role))-\(side)", value, other)
                return "={\(bp(width.points))}{0pt}{\(name)\(pattern == .solid ? "" : ",\(pattern.rawValue)")}"
            }
            // One line all around follows rounded corners.
            if let first = box.borderTop, sides.allSatisfy({ $0.1 == first }) {
                return line("border", first, dark.borderTop).map { ["borderline" + $0] } ?? []
            }
            return sides.compactMap { side in line(side.0, side.1, side.2).map { "borderline \(side.0)" + $0 } }
        }

        /// The space inside a box, with the room its lines take.
        func padding(_ style: ResolvedRoleStyle, inline: Double, block: Double, start: Double = 0) -> [String] {
            func width(_ border: ResolvedBorder?) -> Double {
                if case .line(let width, _, _)? = border { width.points } else { 0 }
            }
            let x = style.box.paddingInline?.points ?? inline
            let y = style.box.paddingBlock?.points ?? block
            return [
                "left=\(bp(x + start + width(style.box.borderStart)))", "right=\(bp(x + width(style.box.borderEnd)))",
                "top=\(bp(y + width(style.box.borderTop)))", "bottom=\(bp(y + width(style.box.borderBottom)))",
            ]
        }

        func corner(_ radius: ThemeLength) -> String {
            radius.value == 0 ? "sharp corners" : "rounded corners,arc=\(bp(radius.points))"
        }

        // MARK: Lists

        mutating func lists() {
            var item = light.style(for: .listItem)
            let spacing = (item.layout.itemSpacing ?? ThemeLength(4)).points - paragraphGap
            if item.size != nil, item.layout.leading == nil { item.layout.leading = textLeading }
            define(
                "listitem", look(item, color: true) + (item.layout.alignment.map(alignment) ?? ""))
            for (listRole, markerRole, environment) in [
                (DocumentStyleRole.unorderedList, DocumentStyleRole.unorderedMarker, "itemize"),
                (.orderedList, .orderedMarker, "enumerate"),
            ] {
                let list = light.style(for: listRole).layout
                let marker = light.style(for: markerRole)
                define("\(environment)@marker", look(marker, color: true))
                var keys = [
                    "itemsep=\(bp(spacing))", "parsep=\\parskip", "partopsep=0pt",
                    "before=\\doctheme@listitem", "font=\\doctheme@\(environment)@marker",
                ]
                let indent = points(list.indent) ?? "18bp"
                if list.markerPosition == .inside {
                    keys += ["leftmargin=\(indent)", "labelindent=0pt", "itemindent=!", "align=left", "labelwidth=0pt"]
                } else {
                    keys += ["leftmargin=\(indent)", "labelsep=.4em", "align=right"]
                }
                // Lists inside a list stand close to their item unless the theme says otherwise.
                let before = list.before?.points
                let after = list.after?.points
                let kind = marker.marker ?? (environment == "itemize" ? .disc : .decimal)
                func space(_ base: Double) -> (before: Double, after: Double) {
                    let above = max(before ?? base, base)
                    return (above - paragraphGap, max(after ?? base, base) - above)
                }
                let outer = space(paragraphGap)
                let inner = space(0)
                keys += [
                    "topsep=\\doctheme@nested{\(bp(outer.before))}{\(bp(inner.before))}",
                    "after=\\doctheme@afterlist{\\doctheme@nested{\(bp(outer.after))}{\(bp(inner.after))}}",
                ]
                // enumitem forgets the keys of an environment when a level gets its own, so each level has all.
                for (level, counter) in [(1, "enumi"), (2, "enumii"), (3, "enumiii"), (4, "enumiv")] {
                    let label = environment == "itemize" ? bullet(kind) : numbering(kind, counter: counter) + "."
                    lines.append("\\setlist[\(environment),\(level)]{\(keys.joined(separator: ",")),label=\(label)}")
                }
            }

            for (role, state) in [(DocumentStyleRole.checkedMarker, "checked"), (.uncheckedMarker, "unchecked")] {
                let style = light.style(for: role)
                let paint = foreground(style) ?? color("ink", light.ink, theme.dark.ink)
                let background = fill(style)
                let fill = background.map {
                    $0.first == $0.second
                        ? "fill=\($0.first)"
                        : "left color=\($0.first),right color=\($0.second),shading angle=\(number(90 - $0.degrees))"
                }
                let size = style.size?.points ?? textSize * 0.9
                func at(_ x: Double, _ y: Double) -> String { "(\(bp(x * size)),\(bp(y * size)))" }
                let check = "\\draw[\(paint),line width=\(bp(size * 0.11)),line cap=round,line join=round]"
                    + "\(at(0.24, 0.5))--\(at(0.43, 0.3))--\(at(0.77, 0.7));"
                lines.append(
                    "\\newcommand\\doctheme@task@\(state){\\doctheme@taskbox{\(bp(size))}{"
                        + "\\path[draw=\(paint),line width=\(bp(size * 0.06)),rounded corners=\(bp(size * 0.12))"
                        + (fill.map { "," + $0 } ?? "") + "]\(at(0.03, 0.03))rectangle\(at(0.97, 0.97));"
                        + (role == .checkedMarker ? check : "") + "}}")
            }
            var task = light.style(for: .taskListItem)
            if task.size != nil, task.layout.leading == nil { task.layout.leading = textLeading }
            define("taskitem", look(task, color: true) + (task.layout.alignment.map(alignment) ?? ""))
            // The space above an item is the item's own, as with margins in CSS.
            define("taskspace", task.layout.itemSpacing.map { "\\itemsep\(bp($0.points - paragraphGap))\\relax" } ?? "")
        }

        func bullet(_ kind: StyleMarkerKind) -> String {
            switch kind {
            case .circle: "\\doctheme@circle"
            case .square: "\\doctheme@square"
            default: "\\doctheme@disc"
            }
        }

        func numbering(_ kind: StyleMarkerKind, counter: String) -> String {
            switch kind {
            case .lowerAlpha: "\\alph{\(counter)}"
            case .upperAlpha: "\\Alph{\(counter)}"
            case .lowerRoman: "\\roman{\(counter)}"
            case .upperRoman: "\\Roman{\(counter)}"
            case .decimalLeadingZero: "\\ifnum\\value{\(counter)}<10 0\\fi\\arabic{\(counter)}"
            default: "\\arabic{\(counter)}"
            }
        }

        // MARK: Tables and figures

        mutating func table() {
            let table = light.style(for: .table)
            var header = light.style(for: .tableHeader)
            let cell = light.style(for: .tableBodyCell)
            header.text.weight = header.text.weight ?? .bold
            // As in CSS, the fill of a cell covers that of its row, which covers that of the table.
            func row(_ command: String, _ roles: [DocumentStyleRole]) {
                let style = roles.map { light.style(for: $0) }.first { $0.surface != nil }
                let color = style.flatMap { fill($0)?.first }
                lines.append("\\newcommand\(command){\(color.map { "\\rowcolor{\($0)}" } ?? "")}")
            }
            row("\\docheaderrow", [.tableHeader, .tableHeaderRow, .table])
            row("\\docbodyrow", [.tableBodyCell, .tableBodyRow, .table])
            for (command, style) in [("dochead", header), ("doccell", cell)] {
                let x = bp(style.box.paddingInline?.points ?? 5)
                let y = bp(style.box.paddingBlock?.points ?? 4)
                lines.append(
                    "\\newcommand\\\(command)[1]{{\(look(style, color: true))\\doctheme@strut{\(y)}\\hspace*{\(x)}#1\\hspace*{\(x)}}}")
            }
            let rule = foreground(table) ?? color("rule", light.rule, theme.dark.rule)
            let before = max(table.layout.before?.points ?? 0, paragraphGap)
            let after = max(table.layout.after?.points ?? 0, paragraphGap)
            lines.append(
                "\\newenvironment{doctable}{\\doctheme@table{\(rule)}{\(bp(before))}{\(bp(after))}}{\\doctheme@endtable}")
        }

        mutating func figures() {
            for (role, kind) in [(DocumentStyleRole.image, "image"), (.diagram, "diagram"), (.displayMath, "math")] {
                var style = light.style(for: role)
                let shows = style.surface != nil || style.box.hasLine
                var keys = [keys(style, bar: nil, padding: shows ? (6, 6) : (0, 0))]
                if let measure = style.layout.measure { keys.append("width=\\doctheme@atmost{\(bp(measure.points))}") }
                // Display math stands in the middle by itself; the other two are pictures.
                if role != .displayMath {
                    switch style.layout.alignment {
                    case .center?, nil: keys += ["halign=center", "center"]
                    case .end?: keys += ["halign=right", "flush right"]
                    case .start?, .justify?: keys.append("halign=left")
                    }
                    lines.append("\\newtcolorbox{doctheme@figure@\(kind)}{doctheme block,\(keys.joined(separator: ","))}")
                } else {
                    style.font = nil
                    define("displaymath", look(style, color: true) + "\\doctheme@nodisplayskip")
                    lines.append(
                        "\\newtcolorbox{doctheme@figure@\(kind)}{doctheme block,before upper=\\doctheme@displaymath,"
                            + "\(keys.joined(separator: ","))}")
                }
            }
            let caption = light.style(for: .figureCaption)
            define(
                "caption",
                "\\doctheme@base" + look(caption, color: true) + alignment(caption.layout.alignment ?? .center))
            lines += [
                "\\newcommand\\doctheme@captionbefore{\(points(caption.layout.before) ?? "6bp")}",
                "\\newcommand\\doctheme@captionafter{\(points(caption.layout.after) ?? "0bp")}",
            ]
        }

        mutating func footnotes() {
            var note = light.style(for: .footnote)
            note.layout.leading = note.layout.leading ?? light.leading
            let size = (note.size ?? ThemeLength(14)).points
            let leading = note.layout.leading ?? 1.4
            lines.append(
                "\\renewcommand\\footnotesize{\\@setfontsize\\footnotesize{\(bp(size))}{\(bp(size * leading))}}")
            note.size = nil
            define("footnote", "\\doctheme@base" + look(note, color: true))
            if let before = note.layout.before { lines.append("\\setlength{\\skip\\footins}{\(bp(before.points))}") }
            var reference = light.style(for: .footnoteReference)
            let mark = reference.size.map { "\\fontsize{\(bp($0.points))}{0pt}\\selectfont" } ?? ""
            reference.size = nil
            define("footnotemark", look(reference, color: true) + mark)
        }

        // MARK: Values

        mutating func define(_ name: String, arguments: Int = 0, _ body: String) {
            let command = name.contains("@") ? "\\@namedef{doctheme@\(name)}" : "\\newcommand\\doctheme@\(name)"
            lines.append("\(command)\(arguments == 0 ? "" : "[\(arguments)]"){\(body)}")
        }

        mutating func letter(_ font: ResolvedFont) -> String {
            let fallback =
                switch font.generic {
                case .serif: "\\rmfamily"
                case .sansSerif: "\\sffamily"
                case .monospace: "\\ttfamily"
                }
            if font.isSystem { return font.generic.rawValue }
            let known = families.firstIndex(of: font.family)
            let letter = String(UnicodeScalar(UInt8(97 + (known ?? families.count) % 26)))
                + String(repeating: "x", count: (known ?? families.count) / 26)
            if known == nil {
                families.append(font.family)
                declarations.append("\\doctheme@declare{\(letter)}{\(LaTeXPageProjector.fontName(font.family))}{\(fallback)}")
            }
            return letter
        }

        /// The name of a color. Only colors that a rule uses are written.
        mutating func color(_ key: String, _ light: ThemeColorValue, _ dark: ThemeColorValue) -> String {
            if !colors.contains(where: { $0.name == key }) { colors.append((key, light, dark)) }
            return "doctheme-\(key)"
        }

        mutating func foreground(_ style: ResolvedRoleStyle) -> String? {
            guard let light = style.foreground else { return nil }
            return color(key(style.role), light, theme.dark.style(for: style.role).foreground ?? light)
        }

        func key(_ role: DocumentStyleRole) -> String {
            role.headingLevel.map { "heading-\($0)" } ?? role.rawValue.replacingOccurrences(of: ".", with: "-")
        }

        func alignment(_ alignment: StyleAlignment) -> String {
            switch alignment {
            case .start: "\\RaggedRight"
            case .center: "\\Centering"
            case .end: "\\RaggedLeft"
            case .justify: "\\justifying"
            }
        }

        /// For large text on few lines. The commands of `ragged2e` stretch a line too little for it.
        func lineAlignment(_ alignment: StyleAlignment) -> String {
            switch alignment {
            case .start: "\\raggedright"
            case .center: "\\centering"
            case .end: "\\raggedleft"
            case .justify: "\\justifying"
            }
        }

        func points(_ length: ThemeLength?) -> String? { length.map { bp($0.points) } }
        /// TeX's own point is 1/72.27 inch; `bp` is the point of CSS and Typst.
        func bp(_ value: Double) -> String { number(value) + "bp" }
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
    }

    /// What every package has: colors for both modes, fonts with their
    /// weights, boxes, and the commands for what LaTeX has no element for.
    private static let helpers = #"""
        \RequirePackage{iftex}
        \RequireLuaTeX
        \RequirePackage{lmodern}
        \RequirePackage{fontspec}
        \RequirePackage{xcolor}
        \RequirePackage{colortbl}
        \RequirePackage{ragged2e}
        \RequirePackage{titlesec}
        \RequirePackage{enumitem}
        \RequirePackage{booktabs}
        \RequirePackage{longtable}
        \RequirePackage{fvextra}
        \RequirePackage{lua-ul}
        \RequirePackage{caption}
        \RequirePackage{tcolorbox}
        \tcbuselibrary{skins,breakable}

        % Every color has a light and a dark value. The rules use the name without the mode.
        \let\doctheme@colors\@empty
        \newcommand\doctheme@color[3]{%
          \definecolor{doctheme-light-#1}{HTML}{#2}\definecolor{doctheme-dark-#1}{HTML}{#3}%
          \g@addto@macro\doctheme@colors{\doctheme@pick{#1}}}
        \newcommand\doctheme@mode[1]{%
          \def\doctheme@pick##1{\colorlet{doctheme-##1}{doctheme-#1-##1}}\doctheme@colors}
        \define@key{doctheme}{mode}{\doctheme@mode{#1}}
        \newcommand\docthemesetup[1]{\setkeys{doctheme}{#1}}

        % A family by its letter. A medium or semibold face is used if it is installed.
        \newcommand\doctheme@declare[3]{%
          \edef\@tempa{\unexpanded{\doctheme@family{#1}}{\detokenize{#2}}\unexpanded{{#3}}}\@tempa}
        \newcommand\doctheme@family[3]{%
          \IfFontExistsTF{#2}{%
            \let\doctheme@features\@empty
            \@namedef{doctheme@md@#1}{m}\@namedef{doctheme@sb@#1}{b}%
            \doctheme@face{#1}{md}{medium}{#2 Medium}\doctheme@face{#1}{sb}{semibold}{#2 SemiBold}%
            \edef\@tempa{\noexpand\newfontfamily\expandafter\noexpand\csname doctheme@family@#1\endcsname{#2}%
              [\unexpanded\expandafter{\doctheme@features}]}\@tempa
            \@namedef{doctheme@use@#1}{\@nameuse{doctheme@family@#1}\def\doctheme@current{#1}}%
          }{%
            \PackageWarningNoLine{doctheme}{The font #2 isn't installed}%
            \@namedef{doctheme@use@#1}{#3\def\doctheme@current{none}}%
          }}
        \newcommand\doctheme@face[4]{%
          \IfFontExistsTF{#4}{\@namedef{doctheme@#2@#1}{#3}%
            \g@addto@macro\doctheme@features{FontFace={#3}{n}{#4},}%
            \IfFontExistsTF{#4 Italic}{\g@addto@macro\doctheme@features{FontFace={#3}{it}{#4 Italic},}}{}}{}}
        \newcommand\doctheme@current{none}
        \@namedef{doctheme@md@none}{m}\@namedef{doctheme@sb@none}{b}
        \@namedef{doctheme@use@serif}{\rmfamily\def\doctheme@current{none}}
        \@namedef{doctheme@use@sans-serif}{\sffamily\def\doctheme@current{none}}
        \@namedef{doctheme@use@monospace}{\ttfamily\def\doctheme@current{none}}
        \newcommand\doctheme@font[1]{\@nameuse{doctheme@use@#1}}
        \newcommand\doctheme@medium{\fontseries{\@nameuse{doctheme@md@\doctheme@current}}\selectfont}
        \newcommand\doctheme@semibold{\fontseries{\@nameuse{doctheme@sb@\doctheme@current}}\selectfont}

        % The line height follows the size.
        \newcommand\doctheme@ratio{1.2}
        \newcommand\doctheme@size[1]{\fontsize{#1}{\doctheme@ratio\dimexpr#1\relax}\selectfont}
        \newcommand\doctheme@lead[1]{\def\doctheme@ratio{#1}\doctheme@size{\f@size pt}}

        \tcbset{doctheme/.style={enhanced jigsaw,sharp corners,frame hidden,boxrule=0pt,boxsep=0pt,coltext=.},
          doctheme block/.style={doctheme,parbox=false}}

        % A box in a line that leaves the distance to the next line as it is.
        \newsavebox\doctheme@box
        \newcommand\doctheme@smash[1]{%
          \leavevmode\begingroup\setbox\doctheme@box\hbox{#1}\ht\doctheme@box\z@\dp\doctheme@box\z@
          \box\doctheme@box\endgroup}

        % LaTeX's own commands, after the packages of the document have defined them.
        \AtBeginDocument{%
          \DeclareRobustCommand\textbf[1]{\doctheme@strong{#1}}%
          \DeclareRobustCommand\emph[1]{\doctheme@emph{#1}}%
          \DeclareRobustCommand\sout[1]{\doctheme@strike{#1}}%
          \ifdefined\href
            \hypersetup{hidelinks}%
            \NewCommandCopy\doctheme@href\href
            \DeclareDocumentCommand\href{O{}mm}{\doctheme@href[#1]{#2}{\doctheme@link{#3}}}%
            \NewCommandCopy\doctheme@hyperref\hyperref
            \DeclareDocumentCommand\hyperref{om}{%
              \IfNoValueTF{#1}{\doctheme@hyperref{#2}}{\doctheme@hyperref[#1]{\doctheme@link{#2}}}}%
            \pdfstringdefDisableCommands{\let\doccode\@firstofone\let\docmath\@firstofone\let\sout\@firstofone}%
          \fi}

        % A line of the title block or the title of the contents: space, style, text.
        \newcommand\doctheme@line[4]{%
          \par\ifdim#1>\z@\addvspace{#1}\fi\begingroup#3#4\par\nobreak\endgroup\vskip#2\relax}
        \newcommand\doctheme@subtitle{}
        \newcommand\doctheme@ifprints[1]{%
          \setbox\doctheme@box\hbox{\let\thanks\@gobble\let\and\space#1}%
          \ifdim\wd\doctheme@box>\z@\expandafter\@firstoftwo\else\expandafter\@secondoftwo\fi}
        \newcommand\doctheme@maketitle{%
          \doctitle{\@title}%
          \doctheme@ifprints\doctheme@subtitle{\docsubtitle{\doctheme@subtitle}}{}%
          \def\and{\unskip, \ignorespaces}%
          \doctheme@ifprints\@author
            {\docbyline{\@author\doctheme@ifprints\@date{ \textperiodcentered\ \@date}{}}}%
            {\doctheme@ifprints\@date{\docbyline{\@date}}{}}}

        % \begin{docalert}{note}{Note}
        \NewDocumentEnvironment{docalert}{mm}{%
          \begin{doctheme@alertbox@#1}{\@nameuse{doctheme@alerttitle@#1}#2\par}%
        }{\end{doctheme@alertbox@#1}}

        % \begin{docfigure}{image}, {diagram} or {math}, with \doccaption inside or after it.
        \NewDocumentEnvironment{docfigure}{m}{\begin{doctheme@figure@#1}}{\end{doctheme@figure@#1}}
        \newcommand\doccaption[1]{%
          \par\begingroup\parskip\z@skip\vskip\doctheme@captionbefore\relax
          \doctheme@caption#1\par\vskip\doctheme@captionafter\relax\endgroup}
        \DeclareCaptionFont{doctheme}{\doctheme@caption}
        \captionsetup{font=doctheme}
        \newcommand\doctheme@atmost[1]{\ifdim#1<\linewidth#1\else\linewidth\fi}
        \newcommand\doctheme@nodisplayskip{%
          \abovedisplayskip\z@skip\belowdisplayskip\z@skip\abovedisplayshortskip\z@skip\belowdisplayshortskip\z@skip}

        % Lists: the space after a list may differ from the one before it.
        \newcommand\doctheme@nested[2]{\ifnum\@listdepth>\@ne#2\else#1\fi}
        \newcommand\doctheme@afterlist[1]{\@topsepadd\dimexpr\@topsepadd+#1\relax}
        \newcommand\doctheme@disc{\textbullet}
        \newcommand\doctheme@circle{\raisebox{.25ex}{\tikz\draw[line width=.06em](0,0)circle[radius=.16em];}}
        \newcommand\doctheme@square{\raisebox{.25ex}{\rule{.35em}{.35em}}}

        % \begin{doctaskitem}{1} is an item with a checked box, {0} one with an empty box.
        \newcommand\doctheme@taskbox[2]{%
          \raisebox{\dimexpr(\fontcharht\font`X-#1)/2\relax}[0pt][0pt]{\begin{tikzpicture}#2\end{tikzpicture}}}
        \DeclareRobustCommand\doctask[1]{\ifnum#1=\z@\doctheme@task@unchecked\else\doctheme@task@checked\fi}
        \newenvironment{doctaskitem}[1]{\doctheme@taskspace\item[\doctask{#1}]\doctheme@taskitem}{\par}

        % \begin{doctable} stands around a longtable or tabular whose cells use \dochead and \doccell.
        \newcommand\doctheme@strut[1]{%
          \dimen@\f@baselineskip\relax
          \rule[-\dimexpr.3\dimen@+#1\relax]{0pt}{\dimexpr\dimen@+#1+#1\relax}}
        \newcommand\doctheme@table[3]{%
          \par\setlength\tabcolsep{0pt}\arrayrulecolor{#1}%
          \setlength\aboverulesep{0pt}\setlength\belowrulesep{0pt}%
          \setlength\heavyrulewidth{.5bp}\setlength\lightrulewidth{.5bp}%
          \renewcommand\arraystretch{0}\setlength\extrarowheight{0pt}%
          \setlength\LTpre{0pt}\setlength\LTpost{0pt}\setlength\LTleft{0pt}\setlength\LTright{\fill}%
          \edef\doctheme@below{\the\dimexpr#3-\parskip\relax}\parskip\z@skip\vskip#2\relax}
        \newcommand\doctheme@endtable{%
          \par\nointerlineskip\vskip\doctheme@below\relax\arrayrulecolor{.}}

        \let\doctheme@makefntext\@makefntext
        \renewcommand\@makefntext[1]{\doctheme@makefntext{\doctheme@footnote#1}}
        \renewcommand\@makefnmark{\hbox{\@textsuperscript{\normalfont\doctheme@footnotemark\@thefnmark}}}
        """#
}
