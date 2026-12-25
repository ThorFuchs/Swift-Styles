import Foundation

/// What a document says about itself in its headers and footers.
public struct PageDocumentInfo: Equatable, Sendable {
    public var title: String?
    public var author: String?
    /// The date as the document shows it, already in its language.
    public var date: String?
    /// The heading level that starts a chapter. Markdown that keeps level 1
    /// for the document title has its chapters at level 2.
    public var chapterLevel: Int

    public init(title: String? = nil, author: String? = nil, date: String? = nil, chapterLevel: Int = 1) {
        self.title = title
        self.author = author
        self.date = date
        self.chapterLevel = min(max(chapterLevel, 1), 6)
    }

    /// What the headers and footers of a page style ask for and the document
    /// doesn't say. Those places stay empty.
    public func missing(for style: PageStyle) -> Set<PageContent> {
        style.documentContents.filter {
            switch $0 {
            case .documentTitle: title == nil
            case .author: author == nil
            case .date: date == nil
            default: false
            }
        }
    }
}

/// A page style as a Typst module.
public struct TypstPageModule: Equatable, Sendable {
    /// The module's source.
    public let source: String
    /// The families the module names.
    public let families: [String]
    /// The families of the theme that weren't available.
    public let missingFamilies: [String]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a page style into a Typst module. It stands beside the theme's
/// module, and its show rule comes after the theme's:
///
/// ```typst
/// #import "theme.typ": theme
/// #import "page.typ": page-style, page-cover
/// #show: theme
/// #show: page-style.with(title: "Handbook")
/// #page-cover[Handbook]
/// …
/// #page-landscape[…]
/// #page-index(chapter: true)[= Index …]
/// ```
///
/// `page-cover` is optional and comes first. `page-landscape` and
/// `page-index` hold a part of the document on pages of its own, and
/// `chapter` says that it starts with the heading of a chapter. The module finds chapters by
/// their headings, so headings that start chapters must not be inside a
/// container such as a block.
public enum TypstPageProjector {
    /// The lines that use a module at `path` from a file in the same folder,
    /// after ``TypstThemeProjector/importLines(path:mode:)``.
    public static func importLines(
        path: String = "page.typ", info: PageDocumentInfo = .init(), mode: ThemeMode = .light
    ) -> String {
        var arguments: [String] = []
        if mode == .dark { arguments.append("mode: \"dark\"") }
        if let title = info.title { arguments.append("title: \(quoted(title))") }
        if let author = info.author { arguments.append("author: \(quoted(author))") }
        if let date = info.date { arguments.append("date: \(quoted(date))") }
        if info.chapterLevel != 1 { arguments.append("chapter-level: \(info.chapterLevel)") }
        let show = arguments.isEmpty ? "page-style" : "page-style.with(\(arguments.joined(separator: ", ")))"
        return "#import \(quoted(path)): page-style, page-cover, page-landscape, page-index\n#show: \(show)\n"
    }

    /// The module of a page style with the look a theme gives it.
    public static func module(
        for style: PageStyle, theme: ResolvedTheme, options: TypstThemeOptions = .init(path: "page.typ")
    ) throws -> TypstPageModule {
        var writer = Writer(style: try style.validated(), theme: theme, options: options)
        return writer.write()
    }

    private struct Writer {
        let style: PageStyle
        let theme: ResolvedTheme
        let options: TypstThemeOptions
        let palette: PagePalette
        /// Writes fonts, sizes and weights the way the theme's module does.
        var text: TypstThemeProjector.Writer
        var arguments: [DocumentStyleRole: String] = [:]
        var lines: [String] = []

        init(style: PageStyle, theme: ResolvedTheme, options: TypstThemeOptions) {
            self.style = style
            self.theme = theme
            self.options = options
            palette = PagePalette(style: style, theme: theme)
            text = .init(theme: theme, options: options)
        }

        mutating func write() -> TypstPageModule {
            for role in [DocumentStyleRole.pageHeader, .pageFooter, .pageNumber, .pageWatermark] {
                arguments[role] = textArguments(role)
            }
            lines = [
                "// Page style “\(comment(style.name))”, revision \(style.revision), made by \(comment(options.generator)).",
                "// Applying a page style again replaces this file.",
                "//",
                "// Use it at the top of the main file, after the theme:",
                "//   #import \"\(comment(options.path))\": page-style, page-cover, page-landscape, page-index",
                "//   #show: page-style.with(title: \"…\")",
                "",
                "#let page-colors = (",
            ]
            for mode in ThemeMode.allCases {
                lines.append("  \(mode == .light ? "light" : "dark"): (")
                for (name, color) in palette.colors(theme.mode(mode)) { lines.append("    \(name): rgb(\"\(color.hex)\"),") }
                lines.append("  ),")
            }
            lines.append(")")
            helpers()
            cover()
            pages()
            sections()
            return TypstPageModule(
                source: lines.joined(separator: "\n") + "\n", families: text.families, missingFamilies: text.missing,
                diagnostics: text.diagnostics + palette.diagnostics())
        }

        /// Font, size, weight and slant of a role. A header stands outside the
        /// text, so it names the body font instead of inheriting it. A page
        /// number inherits from the header or footer around it. The size of a
        /// watermark is written where it is drawn.
        mutating func textArguments(_ role: DocumentStyleRole) -> String {
            var style = theme.light.style(for: role)
            if style.font == nil && role != .pageNumber { style.font = theme.light.style(for: .body).font }
            if role == .pageWatermark { style.size = nil }
            return text.textArguments(style, role: role).map { $0 + ", " }.joined()
        }

        /// Functions the pages use. A chapter leaves two marks, where the text
        /// before it ends and where it starts; pages between them are empty.
        mutating func helpers() {
            let leftmost = style.margins.inside.points > style.margins.outside.points ? style.margins.inside : style.margins.outside
            lines += [
                "",
                "#let page-kind() = {",
                "  let here-page = here().page()",
                "  let ends = query(<page-style-end>)",
                "  for (index, start) in query(<page-style-start>).enumerate() {",
                "    let start-page = start.location().page()",
                "    if start-page == here-page and start.value == \"chapter\" { return \"opener\" }",
                "    if here-page >= start-page { continue }",
                "    let end = ends.at(index).location()",
                "    let place = end.position()",
                "    // After a part with pages of its own, the last text ends at the top of an empty page.",
                "    let fresh = place.y <= \(length(style.margins.top)) + 1pt and place.x <= \(length(leftmost)) + 1pt",
                "    if end.page() < here-page or (end.page() == here-page and fresh) { return \"blank\" }",
                "  }",
                "  \"text\"",
                "}",
                "",
                "// The first heading of a level on the page, or the last one before it.",
                "#let page-heading(level, parent: none) = {",
                "  let here-page = here().page()",
                "  let headings = query(heading.where(level: level)).filter(it => it.location().page() <= here-page)",
                "  if headings.len() == 0 { return none }",
                "  let on-page = headings.filter(it => it.location().page() == here-page)",
                "  let found = if on-page.len() > 0 { on-page.first() } else { headings.last() }",
                "  if parent != none {",
                "    let parents = query(heading.where(level: parent)).filter(it => it.location().page() <= here-page)",
                "    if parents.len() > 0 and parents.last().location().page() > found.location().page() { return none }",
                "  }",
                "  show footnote: none",
                "  if found.numbering != none {",
                "    numbering(found.numbering, ..counter(heading).at(found.location()))",
                "    h(0.4em)",
                "  }",
                "  found.body",
                "}",
                "",
                "#let page-band(swap, inside, middle, outside) = grid(",
                "  columns: (1fr, auto, 1fr), align: (left, center, right),",
                "  ..if swap { (outside, middle, inside) } else { (inside, middle, outside) }",
                ")",
                "",
                "#let page-watermark(c, words, angle, opacity) = context {",
                "  let mark(size) = text(size: size, \(arguments[.pageWatermark] ?? "")fill: c.watermark.transparentize(100% - opacity), words)",
            ]
            if let size = theme.light.style(for: .pageWatermark).size {
                lines.append("  place(center + horizon, rotate(-angle, mark(\(text.pt(size)))))")
            } else {
                lines.append("  let fit = page.width * 0.7 / measure(mark(100pt)).width")
                lines.append("  place(center + horizon, rotate(-angle, mark(100pt * fit)))")
            }
            lines.append("}")
        }

        mutating func cover() {
            lines += [
                "",
                "#let page-cover(mode: \"light\", body) = {",
                "  let c = page-colors.at(mode)",
                "  page(margin: \(margins(style.cover.margins ?? style.margins)), columns: 1, header: none, footer: none, "
                    + "fill: c.cover, background: none, {",
                "    set text(fill: c.cover-text)",
                "    show heading: it => block(text(fill: c.cover-text, it.body))",
                "    body",
                "    [#metadata(none)<page-style-end>]",
                "  })",
            ]
            if style.chapterStart == .recto { lines.append("  pagebreak(weak: true, to: \"odd\")") }
            lines += ["  [#metadata(\"cover\")<page-style-start>]", "}"]
        }

        mutating func pages() {
            if style.chapterStart != .running {
                let to = style.chapterStart == .recto ? ", to: \"odd\"" : ""
                lines += [
                    "",
                    "// Starts a chapter on a page of its own. `page-opened` says that this is done.",
                    "#let page-opened = state(\"page-style-opened\", false)",
                    "#let page-open = {",
                    "  [#metadata(none)<page-style-end>]",
                    "  pagebreak(weak: true\(to))",
                    "  [#metadata(\"chapter\")<page-style-start>]",
                    "}",
                ]
            }
            let size = style.pageSize
            lines += [
                "",
                "#let page-style(mode: \"light\", title: none, author: none, date: none, chapter-level: 1, body) = {",
                "  let c = page-colors.at(mode)",
                "  set page(",
                "    width: \(length(size.width)), height: \(length(size.height)), margin: \(margins(style.margins)),",
                "    binding: \(style.binding.rawValue), columns: \(style.columns.count), fill: c.base,",
                "    numbering: \"\(pattern)\",",
                "    header-ascent: \(length(style.headerGap)), footer-descent: \(length(style.footerGap)),",
            ]
            if style.bleed.value != 0 { lines.append("    bleed: \(length(style.bleed)),") }
            running("header", role: .pageHeader, base: style.header, opener: style.opener.header, blank: style.blank.header)
            running("footer", role: .pageFooter, base: style.footer, opener: style.opener.footer, blank: style.blank.footer)
            background()
            lines.append("  )")
            if style.columns.count > 1 { lines.append("  set columns(gutter: \(length(style.columns.gap)))") }
            if style.chapterStart != .running {
                lines += [
                    "  show heading.where(level: chapter-level): it => context {",
                    "    if page-opened.get() { page-opened.update(false) } else { page-open }",
                    "    it",
                    "  }",
                ]
            }
            if style.numbering.start != 1 { lines.append("  counter(page).update(\(style.numbering.start))") }
            lines += ["  body", "}"]
        }

        /// Functions for parts with pages of their own. A page that has just
        /// begun isn't empty for a page break, so a part that starts a chapter
        /// breaks first and its heading doesn't.
        mutating func sections() {
            lines += ["", "#let page-section(chapter, gutter, body, ..setup) = {"]
            if style.chapterStart != .running { lines.append("  if chapter { page-open }") }
            lines += ["  set columns(gutter: gutter)", "  page(..setup, {"]
            if style.chapterStart != .running { lines.append("    if chapter { page-opened.update(true) }") }
            lines += ["    body", "  })", "}"]
            for section in PageSection.allCases {
                let style = style.style(of: section)
                let size = style.pageSize
                lines += [
                    "#let page-\(section.rawValue)(chapter: false, body) = page-section(",
                    "  chapter, \(length(style.columns.gap)), body, width: \(length(size.width)), height: \(length(size.height)),",
                    "  margin: \(margins(style.margins)), columns: \(style.columns.count),",
                    ")",
                ]
            }
        }

        /// A header or footer that looks up the kind and side of its page.
        mutating func running(
            _ name: String, role: DocumentStyleRole, base: PageRunningText?, opener: PageField<PageRunningText>,
            blank: PageField<PageRunningText>
        ) {
            let kinds = [("opener", opener.resolved(base)), ("blank", blank.resolved(base)), ("text", base)]
                .filter { style.chapterStart != .running || $0.0 != "opener" }
            guard kinds.contains(where: { $0.1.map { !$0.contents.isEmpty } ?? false }) else {
                lines.append("    \(name): none,")
                return
            }
            lines.append("    \(name): context {")
            lines.append("      let verso = \(style.sides == .double ? "calc.even(here().page())" : "false")")
            lines.append("      let swap = \(style.binding == .right ? "not verso" : "verso")")
            lines.append("      let kind = page-kind()")
            lines.append("      set text(\(arguments[role] ?? "")fill: c.\(name))")
            for (kind, text) in kinds {
                guard let text, !text.contents.isEmpty else { continue }
                let recto = band(text.recto, in: name)
                let expression =
                    text.verso.map { "if verso { \(band($0, in: name)) } else { \(recto) }" } ?? recto
                lines.append("      if kind == \"\(kind)\" { \(expression) }")
            }
            lines.append("    },")
        }

        func band(_ band: PageBand, in name: String) -> String {
            let places = [band.inside, band.center, band.outside].map { "{ \(parts($0, in: name)) }" }
            return "page-band(swap, \(places.joined(separator: ", ")))"
        }

        func parts(_ contents: [PageContent], in name: String) -> String {
            guard !contents.isEmpty else { return "none" }
            let number = "text(\(arguments[.pageNumber] ?? "")fill: c.\(name)-number, "
            return contents.map { content in
                switch content {
                case .documentTitle: "title"
                case .author: "author"
                case .date: "date"
                case .chapterTitle: "page-heading(chapter-level)"
                case .sectionTitle: "page-heading(chapter-level + 1, parent: chapter-level)"
                case .pageNumber: "\(number)counter(page).display(\"\(pattern)\"))"
                case .pageCount: "\(number)numbering(\"\(pattern)\", ..counter(page).final()))"
                case .text(let words): "[#\(quoted(words))]"
                }
            }.joined(separator: "; ")
        }

        mutating func background() {
            let kinds = [("opener", style.opener), ("blank", style.blank)]
                .filter { style.chapterStart != .running || $0.0 != "opener" }
            let base = style.watermark.map(mark)
            var cases: [String] = []
            for (kind, variant) in kinds {
                var parts: [String] = []
                if let color = variant.background, color != style.background {
                    parts.append("rect(width: 100%, height: 100%, fill: c.\(kind))")
                }
                if let watermark = variant.watermark.resolved(style.watermark) { parts.append(mark(watermark)) }
                cases.append("      if kind == \"\(kind)\" { \(parts.isEmpty ? "none" : parts.joined(separator: "; ")) }")
            }
            if let base { cases.append("      if kind == \"text\" { \(base) }") }
            guard cases.contains(where: { !$0.hasSuffix("{ none }") }) else { return }
            lines.append("    background: context {")
            lines.append("      let kind = page-kind()")
            lines += cases
            lines.append("    },")
        }

        func mark(_ watermark: PageWatermark) -> String {
            "page-watermark(c, \(quoted(watermark.text)), \(number(watermark.angle))deg, "
                + "\(number(watermark.opacity * 100))%)"
        }

        var pattern: String {
            switch style.numbering.style {
            case .arabic: "1"
            case .lowerRoman: "i"
            case .upperRoman: "I"
            }
        }

        func margins(_ margins: PageMargins) -> String {
            let sides =
                if style.sides == .double {
                    ("inside", "outside")
                } else {
                    style.binding == .left ? ("left", "right") : ("right", "left")
                }
            return "(top: \(length(margins.top)), bottom: \(length(margins.bottom)), "
                + "\(sides.0): \(length(margins.inside)), \(sides.1): \(length(margins.outside)))"
        }

        func length(_ length: PageLength) -> String { number(length.value) + length.unit.rawValue }
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
        func comment(_ text: String) -> String { text.filter { !$0.isNewline } }
    }

    /// A Typst string. Control characters can't end or change it.
    static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case _ where scalar.value < 0x20 || scalar.value == 0x7F:
                result += "\\u{\(String(scalar.value, radix: 16))}"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
