import Foundation

/// The program that turns HTML into pages.
public enum CSSPageRenderer: String, CaseIterable, Sendable {
    /// A formatter with CSS Paged Media and Generated Content for Paged
    /// Media. The output is checked with WeasyPrint.
    case pagedMedia
    /// Printing from Chromium and the browsers and tools built on it.
    case chromium
}

/// What a style sheet for pages needs to know about its document.
public struct CSSPageOptions: Equatable, Sendable {
    public var renderer: CSSPageRenderer
    public var mode: ThemeMode
    /// What the headers and footers say about the document. CSS has no
    /// variables for it, so the style sheet contains the words.
    public var info: PageDocumentInfo
    /// The titles of the chapters in their order. Only Chromium needs them,
    /// because it can't read a title from the page.
    public var chapters: [String]
    /// The element that holds the document, as in ``CSSThemeProjector``.
    public var scope: String

    public init(
        renderer: CSSPageRenderer = .pagedMedia, mode: ThemeMode = .light, info: PageDocumentInfo = .init(),
        chapters: [String] = [], scope: String = "main"
    ) {
        self.renderer = renderer
        self.mode = mode
        self.info = info
        self.chapters = chapters
        self.scope = scope
    }
}

/// A page style as a style sheet.
public struct CSSPageStyleSheet: Equatable, Sendable {
    public let source: String
    /// What the renderer can't show, or shows in another way.
    public let losses: [PageTargetLoss]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a page style into a style sheet for paged output. It comes after the
/// theme's style sheet and has no effect on screens. It needs this markup
/// inside the scope:
///
/// ```html
/// <section class="page-cover">…</section>
/// <section class="page-text">…</section>
/// <section class="page-chapter page-chapter-1">…</section>
/// <section class="page-landscape page-chapter-2">…</section>
/// <section class="page-text page-chapter-2">…</section>
/// <section class="page-index page-chapter page-chapter-3">…</section>
/// ```
///
/// A chapter's section starts with its heading. Text before the first chapter,
/// or all of it if the page style lets chapters run on, stands in `page-text`.
/// Parts on landscape pages and the index stand between these sections, not
/// in them. Such a part, and the text after it, names the chapter it belongs
/// to. It has the class `page-chapter` too if it starts that chapter.
public enum CSSPageProjector {
    public static func stylesheet(
        for style: PageStyle, theme: ResolvedTheme, options: CSSPageOptions = .init()
    ) throws -> CSSPageStyleSheet {
        var writer = Writer(style: try style.validated(), theme: theme, options: options)
        return writer.write()
    }

    private struct Writer {
        var style: PageStyle
        let options: CSSPageOptions
        let mode: ResolvedThemeMode
        let palette: PagePalette
        let colors: [String: String]
        var rules: [String] = []
        var losses: [PageTargetLoss] = []

        init(style: PageStyle, theme: ResolvedTheme, options: CSSPageOptions) {
            self.style = style
            self.options = options
            mode = theme.mode(options.mode)
            palette = PagePalette(style: style, theme: theme)
            colors = Dictionary(uniqueKeysWithValues: palette.colors(mode).map { ($0.0, $0.1.hex) })
        }

        var chromium: Bool { options.renderer == .chromium }
        var opens: Bool { style.chapterStart != .running }

        mutating func lose(_ part: String, _ reason: String) {
            let loss = PageTargetLoss(part: part, reason: reason)
            if !losses.contains(loss) { losses.append(loss) }
        }

        mutating func write() -> CSSPageStyleSheet {
            let name = style.name.filter { !$0.isNewline }.replacingOccurrences(of: "*/", with: "")
                .replacingOccurrences(of: "<", with: "")
            rules = ["/* Page style “\(name)”, revision \(style.revision), for \(options.renderer.rawValue). */"]
            pages()
            cover()
            if opens { openers() }
            if style.sides == .double { blanks() }
            for section in PageSection.allCases { self.section(section) }
            document()
            if chromium { chromiumLosses() }
            if chromium, style.bleed.value != 0 {
                lose("bleed", "Chromium makes pages as large as the paper, without bleed.")
            }
            if style.numbering.start != 1, uses(.pageCount) {
                lose("footer.page-count", "CSS counts the pages and doesn't show the number of the last one.")
            }
            return CSSPageStyleSheet(
                source: rules.joined(separator: "\n") + "\n", losses: losses, diagnostics: palette.diagnostics())
        }

        /// The base page, and what differs on recto and verso.
        mutating func pages() {
            let size = style.pageSize
            var base = ["size: \(length(size.width)) \(length(size.height));", background("base", style.watermark)]
            if !chromium, style.bleed.value != 0 { base.append("bleed: \(length(style.bleed));") }
            let sides = style.sides == .double ? [1, 2] : [1]
            var bySide: [Int: [String]] = [:]
            for page in sides {
                bySide[page] =
                    [margins(style.margins, page: page)] + boxes("top", style.header, page: page)
                    + boxes("bottom", style.footer, page: page)
            }
            if sides.count == 1 { base += bySide[1]! }
            rule("@page", base)
            if sides.count == 2 {
                rule("@page :right", bySide[1]!)
                rule("@page :left", bySide[2]!)
            }
            if style.numbering.start != 1 {
                rule("@page :first", ["counter-set: page \(style.numbering.start);"])
            }
            if chromium, opens, uses(.chapterTitle) {
                for (index, title) in options.chapters.enumerated() {
                    for page in sides {
                        let boxes =
                            boxes("top", style.header, page: page, chapter: title, only: .chapterTitle)
                            + boxes("bottom", style.footer, page: page, chapter: title, only: .chapterTitle)
                        rule("@page page-chapter-\(index + 1)\(side(page))", boxes)
                    }
                }
            }
        }

        /// The pages of a landscape part or an index. Headers and footers come
        /// from the base page.
        mutating func section(_ section: PageSection) {
            let base = style
            defer { style = base }
            style = base.style(of: section)
            let size = style.pageSize
            let name = "page-\(section.rawValue)"
            let sides = style.sides == .double ? [1, 2] : [1]
            func page(_ name: String) {
                rule("@page \(name)", ["size: \(length(size.width)) \(length(size.height));", background("base", style.watermark)])
                for page in sides { rule("@page \(name)\(side(page))", [margins(style.margins, page: page)]) }
            }
            page(name)
            if chromium, opens, uses(.chapterTitle) {
                for (index, title) in options.chapters.enumerated() {
                    page("\(name)-\(index + 1)")
                    for page in sides {
                        rule(
                            "@page \(name)-\(index + 1)\(side(page))",
                            boxes("top", style.header, page: page, chapter: title, only: .chapterTitle)
                                + boxes("bottom", style.footer, page: page, chapter: title, only: .chapterTitle))
                    }
                }
            } else if !chromium, opens {
                page("\(name)-chapter")
                variant("@page \(name)-chapter:nth(1 of \(name)-chapter)", "opener", style.opener)
            }
        }

        mutating func cover() {
            let margins = style.cover.margins ?? style.margins
            rule(
                "@page page-cover",
                [self.margins(margins, page: 1), "background: \(colors["cover"]!);"] + emptyBoxes())
        }

        /// The first page of a chapter. Chromium has no selector for it.
        mutating func openers() {
            guard !chromium else {
                if style.opener != PageVariant() {
                    lose("opener", "Chromium has no selector for the first page of a chapter; it looks like any other page.")
                }
                return
            }
            variant("@page page-chapter:nth(1 of page-chapter)", "opener", style.opener)
        }

        mutating func blanks() {
            guard style.chapterStart == .recto, !chromium else { return }
            variant("@page :blank", "blank", style.blank)
        }

        mutating func variant(_ selector: String, _ kind: String, _ variant: PageVariant) {
            let header = variant.header.resolved(style.header)
            let footer = variant.footer.resolved(style.footer)
            rule(selector, [background(kind, variant.watermark.resolved(style.watermark))])
            for page in style.sides == .double ? [1, 2] : [1] {
                var declarations: [String] = []
                if variant.header != .inherit { declarations += boxes("top", header, page: page, clearing: true) }
                if variant.footer != .inherit { declarations += boxes("bottom", footer, page: page, clearing: true) }
                rule(selector + side(page), declarations)
            }
        }

        mutating func document() {
            let scope = options.scope
            let columns =
                style.columns.count == 1
                ? []
                : [
                    "column-count: \(style.columns.count);", "column-gap: \(length(style.columns.gap));",
                    "column-fill: auto;",
                ]
            var print: [String] = []
            func add(_ selector: String, _ declarations: [String]) {
                if !declarations.isEmpty { print.append("  \(selector) { \(declarations.joined(separator: " ")) }") }
            }
            // The page has the margins and the background; the theme's are for screens.
            add(":root, body", ["margin: 0;", "padding: 0;", "background: none;"])
            add(scope, ["max-width: none;", "margin: 0;", "padding: 0;"])
            add(".page-cover", ["page: page-cover;", "break-after: \(style.chapterStart == .recto ? "right" : "page");"])
            add(".page-cover, .page-cover *", ["color: \(colors["cover-text"]!) !important;"])
            add(".page-text, .page-chapter", columns)
            for section in PageSection.allCases {
                let columns = style.style(of: section).columns
                add(".page-\(section.rawValue)", [
                    "page: page-\(section.rawValue);", "break-before: page;", "break-after: page;",
                    columns.count == 1 ? "column-count: auto;" : "column-count: \(columns.count);",
                    "column-gap: \(length(columns.gap));", "column-fill: auto;",
                ])
            }
            if opens {
                add(".page-chapter", [
                    "break-before: \(style.chapterStart == .recto ? "right" : "page");", "page: page-chapter;",
                ])
                if chromium, uses(.chapterTitle) {
                    for index in options.chapters.indices {
                        add(".page-chapter-\(index + 1)", ["page: page-chapter-\(index + 1);"])
                    }
                }
                for section in PageSection.allCases {
                    let name = "page-\(section.rawValue)"
                    let columns = style.style(of: section).columns.count
                    add(".\(name).page-chapter", [
                        "page: \(name)\(chromium ? "" : "-chapter");", "column-count: \(columns == 1 ? "auto" : "\(columns)");",
                    ])
                    if chromium, uses(.chapterTitle) {
                        for index in options.chapters.indices {
                            add(".\(name).page-chapter-\(index + 1)", ["page: \(name)-\(index + 1);"])
                        }
                    }
                }
                add(".page-chapter > :first-child", ["break-before: avoid;", "margin-block-start: 0;"])
            }
            if chromium, let watermark = style.watermark {
                let size = mode.style(for: .pageWatermark).size?.points ?? fittingSize(watermark)
                var look = mode.style(for: .pageWatermark)
                look.size = nil
                add(
                    "body::before",
                    [
                        "content: \(CSSPageProjector.quoted(watermark.text));", "position: fixed;", "z-index: -1;",
                        "top: 50%;", "left: 50%;", "white-space: nowrap;", "line-height: 1;",
                        "transform: translate(-50%, -50%) rotate(\(number(-watermark.angle))deg);", text(look),
                        "font-size: \(number(size))pt;", "color: \(colors["watermark"]!);",
                        "opacity: \(number(watermark.opacity));",
                    ])
            }
            if !chromium {
                let chapter = min(options.info.chapterLevel, 6)
                let needsSection = uses(.sectionTitle)
                var strings: [String] = []
                if uses(.chapterTitle) { strings.append("page-chapter content()") }
                if needsSection { strings.append("page-section \"\"") }
                if !strings.isEmpty {
                    add("\(scope) h\(chapter)", ["string-set: \(strings.joined(separator: ", "));"])
                    // The words on the cover aren't a chapter.
                    add(".page-cover h\(chapter), .page-cover h\(min(chapter + 1, 6))", ["string-set: none !important;"])
                }
                if needsSection, chapter < 6 { add("\(scope) h\(chapter + 1)", ["string-set: page-section content();"]) }
            }
            rules.append("@media print {\n\(print.joined(separator: "\n"))\n}")
        }

        mutating func chromiumLosses() {
            if style.chapterStart == .recto {
                lose("chapterStart", "Chromium starts a chapter on the next page, recto or verso, and leaves no page empty.")
            }
            if uses(.chapterTitle), !opens {
                lose("header.chapter-title", "Chromium can't read the title from a page on which a chapter runs on.")
            } else if uses(.chapterTitle), options.chapters.isEmpty {
                lose("header.chapter-title", "The titles of the chapters weren't given, and Chromium can't read them.")
            }
            if uses(.sectionTitle) { lose("header.section-title", "Chromium can't read the title of a section.") }
            if style.watermark != nil {
                lose("watermark", "Chromium centers the watermark on the text and shows it on the cover too.")
            }
        }

        /// Whether a header or footer that this renderer writes says it.
        func uses(_ content: PageContent) -> Bool {
            var texts = [style.header, style.footer]
            if !chromium {
                for variant in (opens ? [style.opener] : []) + (style.chapterStart == .recto ? [style.blank] : []) {
                    texts += [variant.header.resolved(nil), variant.footer.resolved(nil)]
                }
            }
            return texts.contains { $0?.contents.contains(content) ?? false }
        }

        // MARK: Declarations

        func side(_ page: Int) -> String {
            guard style.sides == .double else { return "" }
            return page.isMultiple(of: 2) ? ":left" : ":right"
        }

        func margins(_ margins: PageMargins, page: Int) -> String {
            let right = style.bindsRight(page: page)
            return "margin: \(length(margins.top)) \(length(right ? margins.inside : margins.outside)) "
                + "\(length(margins.bottom)) \(length(right ? margins.outside : margins.inside));"
        }

        func emptyBoxes() -> [String] {
            ["top", "bottom"].flatMap { edge in
                ["left", "center", "right"].map { "@\(edge)-\($0) { content: none; }" }
            }
        }

        /// The margin boxes of a header or footer on one side.
        mutating func boxes(
            _ edge: String, _ running: PageRunningText?, page: Int, clearing: Bool = false, chapter: String? = nil,
            only: PageContent? = nil
        ) -> [String] {
            let role: DocumentStyleRole = edge == "top" ? .pageHeader : .pageFooter
            let band = page.isMultiple(of: 2) ? running?.verso ?? running?.recto : running?.recto
            let swap = style.bindsRight(page: page)
            let places = [
                ("left", swap ? band?.outside : band?.inside), ("center", band?.center),
                ("right", swap ? band?.inside : band?.outside),
            ]
            return places.compactMap { place, contents in
                let contents = contents ?? []
                if let only, !contents.contains(only) { return nil }
                let words = contents.compactMap { self.words($0, chapter: chapter) }
                guard !words.isEmpty else {
                    return clearing ? "@\(edge)-\(place) { content: none; }" : nil
                }
                let isNumber = { (content: PageContent) in content == .pageNumber || content == .pageCount }
                var look = mode.style(for: role)
                var color = colors[edge == "top" ? "header" : "footer"]!
                let number = mode.style(for: .pageNumber)
                if contents.allSatisfy(isNumber) {
                    look.font = number.font ?? look.font
                    look.size = number.size ?? look.size
                    look.text.weight = number.text.weight ?? look.text.weight
                    look.text.slant = number.text.slant ?? look.text.slant
                    color = colors[edge == "top" ? "header-number" : "footer-number"]!
                } else if contents.contains(where: isNumber), styles(number) {
                    lose(
                        DocumentStyleRole.pageNumber.rawValue,
                        "CSS has one look for each place of a header or footer; the number looks like the words beside it.")
                }
                let gap = edge == "top" ? "bottom; padding-bottom: \(length(style.headerGap))" : "top; padding-top: \(length(style.footerGap))"
                return "@\(edge)-\(place) { content: \(words.joined(separator: " ")); \(text(look)) color: \(color); "
                    + "line-height: 1; vertical-align: \(gap); }"
            }
        }

        func styles(_ number: ResolvedRoleStyle) -> Bool {
            number.font != nil || number.size != nil || number.foreground != nil || number.text.weight != nil
                || number.text.slant != nil
        }

        func text(_ style: ResolvedRoleStyle) -> String {
            var style = style
            style.foreground = nil
            if style.font == nil { style.font = mode.style(for: .body).font }
            return CSSThemeProjector.text(style).joined(separator: " ")
        }

        func words(_ content: PageContent, chapter: String?) -> String? {
            let counter =
                switch style.numbering.style {
                case .arabic: ""
                case .lowerRoman: ", lower-roman"
                case .upperRoman: ", upper-roman"
                }
            switch content {
            case .documentTitle: return options.info.title.map(CSSPageProjector.quoted)
            case .author: return options.info.author.map(CSSPageProjector.quoted)
            case .date: return options.info.date.map(CSSPageProjector.quoted)
            case .chapterTitle: return chromium ? chapter.map(CSSPageProjector.quoted) : "string(page-chapter, first)"
            case .sectionTitle: return chromium ? nil : "string(page-section, first)"
            case .pageNumber: return "counter(page\(counter))"
            case .pageCount: return "counter(pages\(counter))"
            case .text(let words): return CSSPageProjector.quoted(words)
            }
        }

        /// The color of a page with its watermark, a picture as large as the page.
        func background(_ kind: String, _ watermark: PageWatermark?) -> String {
            guard let watermark, !chromium else { return "background: \(colors[kind]!);" }
            return "background: \(colors[kind]!) url(\"\(picture(watermark))\") 0 0 / 100% 100% no-repeat;"
        }

        func fittingSize(_ watermark: PageWatermark) -> Double {
            style.pageSize.width.points * 0.7 / CSSPageProjector.estimatedWidth(watermark.text)
        }

        func picture(_ watermark: PageWatermark) -> String {
            let width = style.pageSize.width.points
            let height = style.pageSize.height.points
            let look = mode.style(for: .pageWatermark)
            let size = look.size?.points ?? fittingSize(watermark)
            var attributes = "font-size='\(number(size))'"
            if let font = look.font ?? mode.style(for: .body).font {
                attributes += " font-family=\"\(CSSPageProjector.xml(CSSThemeProjector.family(font)))\""
            }
            if let weight = look.text.weight { attributes += " font-weight='\(CSSThemeProjector.weight(weight))'" }
            if let slant = look.text.slant { attributes += " font-style='\(slant.rawValue)'" }
            // The middle of the capitals is about 0.35 em above the baseline.
            let svg =
                "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 \(number(width)) \(number(height))'>"
                + "<text x='\(number(width / 2))' y='\(number(height / 2 + size * 0.35))' text-anchor='middle' "
                + "transform='rotate(\(number(-watermark.angle)) \(number(width / 2)) \(number(height / 2)))' "
                + "fill='\(colors["watermark"]!)' fill-opacity='\(number(watermark.opacity))' \(attributes)>"
                + "\(CSSPageProjector.xml(watermark.text))</text></svg>"
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._=:/ ")
            return "data:image/svg+xml," + (svg.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }

        mutating func rule(_ selector: String, _ declarations: [String]) {
            guard !declarations.isEmpty else { return }
            rules.append("\(selector) {\n  \(declarations.joined(separator: "\n  "))\n}")
        }

        func length(_ length: PageLength) -> String { number(length.value) + length.unit.rawValue }
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
    }

    /// The width of words in em, close enough to fit a watermark to a page.
    static func estimatedWidth(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) { width, scalar in
            switch scalar {
            case " ", ".", ",", "i", "l", "j", "I", "'", "|", ":", ";", "!": width + 0.3
            case _ where scalar.value >= 0x2E80: width + 1
            case _ where scalar.properties.isUppercase: width + 0.7
            default: width + 0.55
            }
        }
    }

    /// A CSS string that can't end early, also not inside a `style` element.
    static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\", "\"", "<", ">", "&": result += "\\\(String(scalar.value, radix: 16)) "
            case _ where scalar.value < 0x20 || scalar.value == 0x7F: result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    static func xml(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            case _ where scalar.value < 0x20: result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
