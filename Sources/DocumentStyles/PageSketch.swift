import Foundation

/// The kinds of page a page style tells apart.
public enum PageKind: String, CaseIterable, Sendable {
    case cover, opener, text, blank
    /// A page of a landscape part or of an index.
    case landscape, index

    /// The part with pages of its own that it belongs to.
    public var section: PageSection? {
        switch self {
        case .landscape: .landscape
        case .index: .index
        case .cover, .opener, .text, .blank: nil
        }
    }
}

/// Where the parts of one page stand and what its header and footer say, for
/// a preview without a typesetter. All lengths are points from the top-left
/// corner. The projectors make the real pages.
public struct PageSketch: Equatable, Sendable, Identifiable {
    public struct Frame: Equatable, Sendable {
        public var x, y, width, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }
    }

    /// A header or footer, from left to right.
    public struct Band: Equatable, Sendable {
        public var left, center, right: String
        /// The bottom of a header, the top of a footer.
        public var edge: Double

        public var words: String { [left, center, right].filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    /// The page counted from 1.
    public let page: Int
    /// The number the page shows.
    public let label: String
    public let kind: PageKind
    /// Whether it is the back of a sheet. Always false on one-sided paper.
    public let isVerso: Bool
    public let width, height: Double
    /// The area of the text, one frame for each column.
    public let columns: [Frame]
    public let header: Band?
    public let footer: Band?
    public let background: PageColor
    /// The color of the text.
    public let foreground: PageColor
    public let watermark: PageWatermark?

    public var id: Int { page }

    /// A sample document in a page style: a cover, two chapters,
    /// a landscape part and an index.
    /// - Returns: No pages if the style isn't valid.
    public static func sample(
        of style: PageStyle, info: PageDocumentInfo = .init(title: "Document Title", author: "Author", date: "Date")
    ) -> [PageSketch] {
        guard let style = try? style.validated() else { return [] }
        let kinds: [(PageKind, Int)] =
            switch style.chapterStart {
            case .running: [(.cover, 0), (.text, 1), (.text, 1)]
            case .newPage: [(.cover, 0), (.opener, 1), (.text, 1), (.opener, 2)]
            case .recto:
                [(.cover, 0), (.blank, 0), (.opener, 1), (.text, 1), (.text, 1), (.blank, 1), (.opener, 2)]
            }
        let all = kinds + [(.landscape, 2), (.index, 2)]
        return all.enumerated().map { index, kind in
            PageSketch(style: kind.0.section.map(style.style) ?? style, page: index + 1, of: all.count, kind: kind.0, chapter: kind.1, info: info)
        }
    }

    /// Pages that lie open together, from left to right. `nil` is no page.
    public static func spreads(_ pages: [PageSketch], in style: PageStyle) -> [[PageSketch?]] {
        guard style.sides == .double else { return pages.map { [$0] } }
        var result: [[PageSketch?]] = []
        for page in pages {
            if page.isVerso { result.append([page, nil]) } else if page.page == 1 { result.append([nil, page]) } else {
                result[result.count - 1][1] = page
            }
        }
        return style.binding == .left ? result : result.map { $0.reversed() }
    }

    init(style: PageStyle, page: Int, of count: Int, kind: PageKind, chapter: Int, info: PageDocumentInfo) {
        let size = style.pageSize
        self.page = page
        self.kind = kind
        width = size.width.points
        height = size.height.points
        isVerso = style.sides == .double && page.isMultiple(of: 2)
        label = style.numbering.text(style.numbering.start + page - 1)

        var layout = style
        if kind == .cover {
            layout.margins = style.cover.margins ?? style.margins
            layout.columns.count = 1
        }
        let area = layout.textArea(page: page)
        let gap = layout.columns.gap.points
        let columnWidth = (area.width - Double(layout.columns.count - 1) * gap) / Double(layout.columns.count)
        columns = (0..<layout.columns.count).map {
            Frame(x: area.x + Double($0) * (columnWidth + gap), y: area.y, width: columnWidth, height: area.height)
        }

        let variant: PageVariant? =
            switch kind {
            case .cover: PageVariant(header: .remove, footer: .remove, watermark: .remove, background: style.cover.background)
            case .opener: style.opener
            case .blank: style.blank
            case .text, .landscape, .index: nil
            }
        background = variant?.background ?? style.background
        foreground = kind == .cover ? style.cover.foreground : .ink
        watermark = variant?.watermark.resolved(style.watermark) ?? (variant == nil ? style.watermark : nil)

        let last = style.numbering.text(style.numbering.start + count - 1)
        let (label, isVerso) = (label, isVerso)
        func words(_ contents: [PageContent]) -> String {
            contents.map { content in
                switch content {
                case .documentTitle: info.title ?? ""
                case .author: info.author ?? ""
                case .date: info.date ?? ""
                case .chapterTitle: chapter == 0 ? "" : "Chapter \(chapter)"
                case .sectionTitle: chapter == 0 || kind == .opener ? "" : "Section \(chapter).1"
                case .pageNumber: label
                case .pageCount: last
                case .text(let text): text
                }
            }.joined()
        }
        func band(_ running: PageRunningText?, edge: Double) -> Band? {
            guard let running else { return nil }
            let band = isVerso ? running.verso ?? running.recto : running.recto
            guard !band.isEmpty else { return nil }
            let (inside, outside) = (words(band.inside), words(band.outside))
            let swap = style.bindsRight(page: page)
            return Band(
                left: swap ? outside : inside, center: words(band.center), right: swap ? inside : outside, edge: edge)
        }
        let texts = variant.map { ($0.header.resolved(style.header), $0.footer.resolved(style.footer)) }
            ?? (style.header, style.footer)
        header = band(texts.0, edge: style.margins.top.points - style.headerGap.points)
        footer = band(texts.1, edge: size.height.points - style.margins.bottom.points + style.footerGap.points)
    }
}

extension PageNumbering {
    /// A page number as the pages show it.
    public func text(_ number: Int) -> String {
        guard style != .arabic, number > 0 else { return String(number) }
        var rest = number
        var result = ""
        for (value, digits) in [
            (1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"),
            (9, "ix"), (5, "v"), (4, "iv"), (1, "i"),
        ] {
            while rest >= value {
                result += digits
                rest -= value
            }
        }
        return style == .upperRoman ? result.uppercased() : result
    }
}
