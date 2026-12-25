import Foundation

/// A length on paper. Pages are measured in physical units, unlike the
/// scales of a theme, which are `px` and `rem`.
public struct PageLength: Codable, Equatable, Hashable, Sendable {
    public enum Unit: String, Codable, CaseIterable, Sendable {
        case mm, pt
        case inch = "in"
    }

    public var value: Double
    public var unit: Unit

    public init(_ value: Double, _ unit: Unit) {
        self.value = value
        self.unit = unit
    }

    public static func mm(_ value: Double) -> PageLength { .init(value, .mm) }
    public static func pt(_ value: Double) -> PageLength { .init(value, .pt) }
    public static func inch(_ value: Double) -> PageLength { .init(value, .inch) }

    /// The length in points, 72 to the inch.
    public var points: Double {
        switch unit {
        case .mm: value * 72 / 25.4
        case .pt: value
        case .inch: value * 72
        }
    }

    /// The same length in another unit, rounded to what a person would type.
    public func converted(to unit: Unit) -> PageLength {
        guard unit != self.unit else { return self }
        let scale: (points: Double, digits: Double) =
            switch unit {
            case .mm: (72 / 25.4, 10)
            case .pt: (1, 10)
            case .inch: (72, 1000)
            }
        return PageLength((points / scale.points * scale.digits).rounded() / scale.digits, unit)
    }
}

/// A paper size by name, or by its own width and height.
public enum PagePaper: Codable, Equatable, Sendable {
    case named(Name)
    case custom(width: PageLength, height: PageLength)

    public enum Name: String, Codable, CaseIterable, Sendable {
        case a3, a4, a5, b5
        case letter, legal
    }

    /// Width and height as the size is defined, before the orientation.
    public var size: (width: PageLength, height: PageLength) {
        switch self {
        case .named(.a3): (.mm(297), .mm(420))
        case .named(.a4): (.mm(210), .mm(297))
        case .named(.a5): (.mm(148), .mm(210))
        case .named(.b5): (.mm(176), .mm(250))
        case .named(.letter): (.inch(8.5), .inch(11))
        case .named(.legal): (.inch(8.5), .inch(14))
        case .custom(let width, let height): (width, height)
        }
    }

    private enum CodingKeys: String, CodingKey { case name, width, height }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try container.decodeIfPresent(Name.self, forKey: .name) {
            guard !container.contains(.width), !container.contains(.height) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .name, in: container, debugDescription: "A paper has a name or a width and height.")
            }
            self = .named(name)
        } else {
            self = .custom(
                width: try container.decode(PageLength.self, forKey: .width),
                height: try container.decode(PageLength.self, forKey: .height))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .named(let name): try container.encode(name, forKey: .name)
        case .custom(let width, let height):
            try container.encode(width, forKey: .width)
            try container.encode(height, forKey: .height)
        }
    }
}

public enum PageOrientation: String, Codable, CaseIterable, Sendable {
    /// The paper as its size is defined.
    case portrait
    /// The paper turned by a quarter.
    case landscape
}

/// Whether the document is printed on one side of the paper or on both.
public enum PageSides: String, Codable, CaseIterable, Sendable {
    case single
    /// Odd pages are recto, even pages verso. Inside and outside swap sides.
    case double
}

/// The edge where a recto page is bound.
public enum PageBinding: String, Codable, CaseIterable, Sendable {
    case left, right
}

/// The margins around the text. `inside` is the binding edge. A single-sided
/// page keeps it on the same side throughout.
public struct PageMargins: Codable, Equatable, Sendable {
    public var top: PageLength
    public var bottom: PageLength
    public var inside: PageLength
    public var outside: PageLength

    public init(top: PageLength, bottom: PageLength, inside: PageLength, outside: PageLength) {
        self.top = top
        self.bottom = bottom
        self.inside = inside
        self.outside = outside
    }
}

public struct PageColumns: Codable, Equatable, Sendable {
    public var count: Int
    public var gap: PageLength

    public init(count: Int = 1, gap: PageLength = .mm(6)) {
        self.count = count
        self.gap = gap
    }
}

/// Where a chapter begins.
public enum PageChapterStart: String, Codable, CaseIterable, Sendable {
    /// Where the previous one ends.
    case running
    case newPage
    /// On the next odd page, after an empty page if needed.
    case recto
}

public struct PageNumbering: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable {
        case arabic
        case lowerRoman = "lower-roman"
        case upperRoman = "upper-roman"
    }

    public var style: Style
    /// The number of the first page. It doesn't decide what is recto.
    public var start: Int

    public init(style: Style = .arabic, start: Int = 1) {
        self.style = style
        self.start = start
    }
}

/// A color of the theme by its meaning, so that a page style goes with every
/// theme.
public enum PageColor: String, Codable, CaseIterable, Sendable {
    case paper, ink, accent, muted, rule, code

    /// The color the theme gives it.
    public func value(in mode: ResolvedThemeMode) -> ThemeColorValue {
        switch self {
        case .paper: mode.paper
        case .ink: mode.ink
        case .accent: mode.accent
        case .muted: mode.muted
        case .rule: mode.rule
        case .code: mode.code
        }
    }
}

/// Something a header or footer can say. The list is closed: there is no way
/// to pass CSS, Typst or LaTeX.
public enum PageContent: Codable, Equatable, Hashable, Sendable {
    case documentTitle, author, date
    /// The chapter or section in effect on the page.
    case chapterTitle, sectionTitle
    case pageNumber, pageCount
    /// Fixed words.
    case text(String)

    private static let names: [(String, PageContent)] = [
        ("document-title", .documentTitle), ("author", .author), ("date", .date), ("chapter-title", .chapterTitle),
        ("section-title", .sectionTitle), ("page-number", .pageNumber), ("page-count", .pageCount),
    ]

    private enum CodingKeys: String, CodingKey { case text }

    /// A field is a string such as `"page-number"`, fixed words an object:
    /// `{ "text": "Draft" }`.
    public init(from decoder: any Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            self = .text(try container.decode(String.self, forKey: .text))
            return
        }
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        guard let match = Self.names.first(where: { $0.0 == name }) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown page content “\(name)”.")
        }
        self = match.1
    }

    public func encode(to encoder: any Encoder) throws {
        if case .text(let words) = self {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(words, forKey: .text)
        } else {
            var container = encoder.singleValueContainer()
            try container.encode(Self.names.first { $0.1 == self }!.0)
        }
    }
}

/// The three places of a header or footer. Each holds parts that follow one
/// another, such as a page number, “ / ” and the page count.
public struct PageBand: Codable, Equatable, Sendable {
    public var inside: [PageContent]
    public var center: [PageContent]
    public var outside: [PageContent]

    public init(inside: [PageContent] = [], center: [PageContent] = [], outside: [PageContent] = []) {
        self.inside = inside
        self.center = center
        self.outside = outside
    }

    private enum CodingKeys: String, CodingKey { case inside, center, outside }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inside = try container.decodeIfPresent([PageContent].self, forKey: .inside) ?? []
        center = try container.decodeIfPresent([PageContent].self, forKey: .center) ?? []
        outside = try container.decodeIfPresent([PageContent].self, forKey: .outside) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !inside.isEmpty { try container.encode(inside, forKey: .inside) }
        if !center.isEmpty { try container.encode(center, forKey: .center) }
        if !outside.isEmpty { try container.encode(outside, forKey: .outside) }
    }

    /// Everything the band says.
    public var contents: [PageContent] { inside + center + outside }
    public var isEmpty: Bool { contents.isEmpty }
}

/// A header or footer: one band for every page, or its own for verso pages.
public struct PageRunningText: Codable, Equatable, Sendable {
    public var recto: PageBand
    /// `nil` says the same as recto, mirrored.
    public var verso: PageBand?

    public init(_ recto: PageBand, verso: PageBand? = nil) {
        self.recto = recto
        self.verso = verso
    }

    public var contents: [PageContent] { recto.contents + (verso?.contents ?? []) }
}

/// Words across the page, behind the text. The theme's `page.watermark` role
/// gives font and color. Without a size of its own it fits the page width.
public struct PageWatermark: Codable, Equatable, Sendable {
    public var text: String
    /// Degrees counterclockwise.
    public var angle: Double
    /// From 0, invisible, to 1.
    public var opacity: Double

    public init(text: String, angle: Double = 45, opacity: Double = 0.12) {
        self.text = text
        self.angle = angle
        self.opacity = opacity
    }
}

/// What a kind of page does with a part of the base page. In JSON a missing
/// key inherits and `null` removes.
public enum PageField<Value: Codable & Equatable & Sendable>: Equatable, Sendable {
    case inherit
    case remove
    case value(Value)

    /// The value in effect, given the one of the base page.
    public func resolved(_ base: Value?) -> Value? {
        switch self {
        case .inherit: base
        case .remove: nil
        case .value(let value): value
        }
    }
}

/// How a kind of page differs from the base page.
public struct PageVariant: Codable, Equatable, Sendable {
    public var header: PageField<PageRunningText>
    public var footer: PageField<PageRunningText>
    public var watermark: PageField<PageWatermark>
    /// `nil` keeps the background of the base page.
    public var background: PageColor?

    public init(
        header: PageField<PageRunningText> = .inherit, footer: PageField<PageRunningText> = .inherit,
        watermark: PageField<PageWatermark> = .inherit, background: PageColor? = nil
    ) {
        self.header = header
        self.footer = footer
        self.watermark = watermark
        self.background = background
    }

    /// No header and no footer, as on an empty page.
    public static let bare = PageVariant(header: .remove, footer: .remove)

    private enum CodingKeys: String, CodingKey { case header, footer, watermark, background }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func field<Value>(_ key: CodingKeys) throws -> PageField<Value> {
            guard container.contains(key) else { return .inherit }
            return try container.decodeNil(forKey: key) ? .remove : .value(container.decode(Value.self, forKey: key))
        }
        header = try field(.header)
        footer = try field(.footer)
        watermark = try field(.watermark)
        background = try container.decodeIfPresent(PageColor.self, forKey: .background)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        func encode<Value>(_ field: PageField<Value>, _ key: CodingKeys) throws {
            switch field {
            case .inherit: break
            case .remove: try container.encodeNil(forKey: key)
            case .value(let value): try container.encode(value, forKey: key)
            }
        }
        try encode(header, .header)
        try encode(footer, .footer)
        try encode(watermark, .watermark)
        try container.encodeIfPresent(background, forKey: .background)
    }
}

/// The cover, which has no header, footer or watermark.
public struct PageCover: Codable, Equatable, Sendable {
    /// `nil` keeps the margins of the base page.
    public var margins: PageMargins?
    public var background: PageColor
    /// The color of all text on the cover.
    public var foreground: PageColor

    public init(margins: PageMargins? = nil, background: PageColor = .paper, foreground: PageColor = .ink) {
        self.margins = margins
        self.background = background
        self.foreground = foreground
    }
}

/// A part of a document with pages of its own, which the document marks. It
/// starts and ends on a new page.
public enum PageSection: String, Codable, CaseIterable, Sendable {
    /// Wide pages, such as for a table.
    case landscape
    /// An index or register in narrow columns.
    case index
}

/// How the pages of a section differ from the base page. Headers, footers,
/// background and watermark are the same.
public struct PageSectionLayout: Codable, Equatable, Sendable {
    /// `nil` keeps the margins of the base page. If they leave no room on the
    /// turned paper of a landscape page, they turn with it.
    public var margins: PageMargins?
    /// `nil` is one column on landscape pages. For an index it is two, or one
    /// if the page is too narrow.
    public var columns: PageColumns?

    public init(margins: PageMargins? = nil, columns: PageColumns? = nil) {
        self.margins = margins
        self.columns = columns
    }
}

/// Why a page style isn't valid. The detail names the part.
public enum PageStyleError: Error, Equatable, Sendable {
    case unsupportedFormat(Int)
    case invalidIdentity
    case invalidValue(String)
    /// The margins and columns leave too little room for text.
    case noRoomForText
}

/// The layout of the pages of a document: paper, margins, columns, headers
/// and footers, and how covers, chapter openers and empty pages differ.
///
/// A document has a page style beside its theme. The theme decides how a
/// header looks (the `page.*` roles), the page style where it stands and what
/// it says. Views without pages ignore the page style.
public struct PageStyle: Codable, Equatable, Sendable, Identifiable {
    /// The newest format version this package reads. A style has the oldest one
    /// that holds its values, so that earlier versions can still read it:
    /// 2 if it sets ``bleed``, ``landscape`` or ``index``, otherwise 1.
    public static let currentFormatVersion = 2

    public var formatVersion: Int
    public var id: UUID
    /// 0 until first saved, then counting up with each save.
    public var revision: Int
    public var origin: ThemeOrigin
    public var name: String
    public var summary: String

    public var paper: PagePaper
    public var orientation: PageOrientation
    public var sides: PageSides
    public var binding: PageBinding
    public var margins: PageMargins
    public var columns: PageColumns
    public var chapterStart: PageChapterStart
    public var numbering: PageNumbering
    public var background: PageColor
    public var header: PageRunningText?
    public var footer: PageRunningText?
    /// The space between the header and the text.
    public var headerGap: PageLength
    /// The space between the text and the footer.
    public var footerGap: PageLength
    public var watermark: PageWatermark?
    /// How far backgrounds go beyond the cut edge of the paper. Zero makes a
    /// page as large as the paper, for screens and office printers.
    public var bleed: PageLength

    public var cover: PageCover
    /// The first page of a chapter that starts a new page.
    public var opener: PageVariant
    /// A page left empty so that a chapter starts on recto.
    public var blank: PageVariant
    /// The pages of a part marked as landscape.
    public var landscape: PageSectionLayout
    /// The pages of a part marked as index.
    public var index: PageSectionLayout

    public init(
        formatVersion: Int = 1, id: UUID = UUID(), revision: Int = 0,
        origin: ThemeOrigin = .personal, name: String, summary: String = "", paper: PagePaper,
        orientation: PageOrientation = .portrait, sides: PageSides = .single, binding: PageBinding = .left,
        margins: PageMargins, columns: PageColumns = .init(), chapterStart: PageChapterStart = .running,
        numbering: PageNumbering = .init(), background: PageColor = .paper, header: PageRunningText? = nil,
        footer: PageRunningText? = nil, headerGap: PageLength = .mm(6), footerGap: PageLength = .mm(6),
        watermark: PageWatermark? = nil, bleed: PageLength = .mm(0), cover: PageCover = .init(),
        opener: PageVariant = .init(), blank: PageVariant = .bare, landscape: PageSectionLayout = .init(),
        index: PageSectionLayout = .init()
    ) {
        self.formatVersion = formatVersion
        self.id = id
        self.revision = revision
        self.origin = origin
        self.name = name
        self.summary = summary
        self.paper = paper
        self.orientation = orientation
        self.sides = sides
        self.binding = binding
        self.margins = margins
        self.columns = columns
        self.chapterStart = chapterStart
        self.numbering = numbering
        self.background = background
        self.header = header
        self.footer = footer
        self.headerGap = headerGap
        self.footerGap = footerGap
        self.watermark = watermark
        self.bleed = bleed
        self.cover = cover
        self.opener = opener
        self.blank = blank
        self.landscape = landscape
        self.index = index
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, revision, origin, name, summary, paper, orientation, sides, binding, margins, columns
        case chapterStart, numbering, background, header, footer, headerGap, footerGap, watermark, bleed, cover, opener
        case blank, landscape, index
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys) throws -> Value { try container.decode(Value.self, forKey: key) }
        try self.init(
            formatVersion: value(.formatVersion), id: value(.id), revision: value(.revision), origin: value(.origin),
            name: value(.name), summary: value(.summary), paper: value(.paper), orientation: value(.orientation),
            sides: value(.sides), binding: value(.binding), margins: value(.margins), columns: value(.columns),
            chapterStart: value(.chapterStart), numbering: value(.numbering), background: value(.background),
            header: container.decodeIfPresent(PageRunningText.self, forKey: .header),
            footer: container.decodeIfPresent(PageRunningText.self, forKey: .footer), headerGap: value(.headerGap),
            footerGap: value(.footerGap),
            watermark: container.decodeIfPresent(PageWatermark.self, forKey: .watermark),
            bleed: container.decodeIfPresent(PageLength.self, forKey: .bleed) ?? .mm(0), cover: value(.cover),
            opener: value(.opener), blank: value(.blank),
            landscape: container.decodeIfPresent(PageSectionLayout.self, forKey: .landscape) ?? .init(),
            index: container.decodeIfPresent(PageSectionLayout.self, forKey: .index) ?? .init())
    }

    /// Writes the parts of format 2 only if they say something.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(max(formatVersion, neededFormatVersion), forKey: .formatVersion)
        try container.encode(id, forKey: .id)
        try container.encode(revision, forKey: .revision)
        try container.encode(origin, forKey: .origin)
        try container.encode(name, forKey: .name)
        try container.encode(summary, forKey: .summary)
        try container.encode(paper, forKey: .paper)
        try container.encode(orientation, forKey: .orientation)
        try container.encode(sides, forKey: .sides)
        try container.encode(binding, forKey: .binding)
        try container.encode(margins, forKey: .margins)
        try container.encode(columns, forKey: .columns)
        try container.encode(chapterStart, forKey: .chapterStart)
        try container.encode(numbering, forKey: .numbering)
        try container.encode(background, forKey: .background)
        try container.encodeIfPresent(header, forKey: .header)
        try container.encodeIfPresent(footer, forKey: .footer)
        try container.encode(headerGap, forKey: .headerGap)
        try container.encode(footerGap, forKey: .footerGap)
        try container.encodeIfPresent(watermark, forKey: .watermark)
        if bleed.value != 0 { try container.encode(bleed, forKey: .bleed) }
        try container.encode(cover, forKey: .cover)
        try container.encode(opener, forKey: .opener)
        try container.encode(blank, forKey: .blank)
        if landscape != .init() { try container.encode(landscape, forKey: .landscape) }
        if index != .init() { try container.encode(index, forKey: .index) }
    }

    private var neededFormatVersion: Int {
        bleed.value != 0 || landscape != .init() || index != .init() ? 2 : 1
    }

    /// Width and height of the page, with the orientation applied.
    public var pageSize: (width: PageLength, height: PageLength) {
        let size = paper.size
        return orientation == .portrait ? size : (size.height, size.width)
    }

    /// Whether the text of a page has the binding edge on its right.
    /// - Parameter page: The page counted from 1, whatever number it shows.
    public func bindsRight(page: Int) -> Bool {
        (binding == .right) != (sides == .double && page.isMultiple(of: 2))
    }

    /// The area of the text on a page, in points from the top-left corner.
    /// - Parameter page: The page counted from 1, whatever number it shows.
    public func textArea(page: Int) -> (x: Double, y: Double, width: Double, height: Double) {
        let size = pageSize
        let left = bindsRight(page: page) ? margins.outside : margins.inside
        return (
            left.points, margins.top.points, size.width.points - margins.inside.points - margins.outside.points,
            size.height.points - margins.top.points - margins.bottom.points
        )
    }

    /// The style of the pages in a section: paper, margins and columns as they
    /// apply there, and everything else as in this one.
    public func style(of section: PageSection) -> PageStyle {
        var result = self
        switch section {
        case .landscape:
            let size = pageSize
            if size.width.points < size.height.points {
                result.orientation = orientation == .portrait ? .landscape : .portrait
            }
            result.columns = landscape.columns ?? PageColumns(count: 1, gap: columns.gap)
            if let margins = landscape.margins {
                result.margins = margins
            } else if !result.hasRoomForText {
                result.margins = PageMargins(
                    top: margins.inside, bottom: margins.outside, inside: margins.bottom, outside: margins.top)
            }
        case .index:
            result.margins = index.margins ?? margins
            result.columns = index.columns ?? PageColumns(count: 2, gap: columns.gap)
            if index.columns == nil, !result.hasRoomForText { result.columns.count = 1 }
        }
        return result
    }

    /// The style of a page as large as paper and bleed together, for targets
    /// whose page is the sheet before the cut. Text stays where it is.
    var untrimmed: PageStyle {
        guard bleed.value != 0 else { return self }
        func wider(_ length: PageLength, by times: Double = 1) -> PageLength { .pt(length.points + times * bleed.points) }
        func wider(_ margins: PageMargins) -> PageMargins {
            PageMargins(
                top: wider(margins.top), bottom: wider(margins.bottom), inside: wider(margins.inside),
                outside: wider(margins.outside))
        }
        var result = self
        let size = pageSize
        result.orientation = .portrait
        result.paper = .custom(width: wider(size.width, by: 2), height: wider(size.height, by: 2))
        result.margins = wider(margins)
        result.cover.margins = cover.margins.map(wider)
        return result
    }

    /// Whether every column is half an inch wide and high.
    private var hasRoomForText: Bool {
        let area = textArea(page: 1)
        let width = (area.width - Double(columns.count - 1) * columns.gap.points) / Double(columns.count)
        return width >= 36 && area.height >= 36
    }

    /// A new personal style with the same pages.
    public func customizedCopy(name: String? = nil) -> PageStyle {
        var result = self
        result.formatVersion = neededFormatVersion
        result.id = UUID()
        result.name = String((name ?? "\(self.name) Copy").prefix(100))
        result.origin = .personal
        result.revision = 0
        return result
    }

    /// Prints on one side or on both. One side has no recto and no verso, so
    /// it drops the bands of verso pages and starts chapters on a new page
    /// instead of recto.
    public mutating func setSides(_ sides: PageSides) {
        self.sides = sides
        guard sides == .single else { return }
        if chapterStart == .recto { chapterStart = .newPage }
        header?.verso = nil
        footer?.verso = nil
        for path in [\PageStyle.opener, \PageStyle.blank] {
            for field in [\PageVariant.header, \PageVariant.footer] {
                if case .value(var running) = self[keyPath: path][keyPath: field] {
                    running.verso = nil
                    self[keyPath: path][keyPath: field] = .value(running)
                }
            }
        }
    }

    /// The style if every value is in range, or why it isn't valid.
    public func validated() throws -> PageStyle {
        guard (1...Self.currentFormatVersion).contains(formatVersion) else {
            throw PageStyleError.unsupportedFormat(formatVersion)
        }
        let name = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(name.count), summary.count <= 600, revision >= 0 else {
            throw PageStyleError.invalidIdentity
        }
        func check(_ length: PageLength, _ part: String, in range: ClosedRange<Double>) throws {
            guard length.value.isFinite, range.contains(length.points) else { throw PageStyleError.invalidValue(part) }
        }
        let size = pageSize
        // From a visiting card to A0.
        try check(size.width, "paper.width", in: 72...3400)
        try check(size.height, "paper.height", in: 72...3400)

        func check(_ margins: PageMargins, _ part: String) throws {
            for (length, edge) in [
                (margins.top, "top"), (margins.bottom, "bottom"), (margins.inside, "inside"),
                (margins.outside, "outside"),
            ] { try check(length, "\(part).\(edge)", in: 0...3400) }
            guard size.width.points - margins.inside.points - margins.outside.points >= 36,
                size.height.points - margins.top.points - margins.bottom.points >= 36
            else { throw PageStyleError.noRoomForText }
        }
        try check(margins, "margins")
        if let margins = cover.margins { try check(margins, "cover.margins") }
        // More than an inch is a mistake; printers ask for 3 to 5 mm.
        try check(bleed, "bleed", in: 0...72)

        func check(_ columns: PageColumns, _ part: String) throws {
            guard (1...6).contains(columns.count) else { throw PageStyleError.invalidValue("\(part).count") }
            try check(columns.gap, "\(part).gap", in: 0...3400)
        }
        try check(columns, "columns")
        guard hasRoomForText else { throw PageStyleError.noRoomForText }
        for (section, layout) in [(PageSection.landscape, landscape), (.index, index)] {
            if let columns = layout.columns { try check(columns, "\(section.rawValue).columns") }
            if let margins = layout.margins {
                for (length, edge) in [
                    (margins.top, "top"), (margins.bottom, "bottom"), (margins.inside, "inside"),
                    (margins.outside, "outside"),
                ] { try check(length, "\(section.rawValue).margins.\(edge)", in: 0...3400) }
                guard margins.top.points >= headerGap.points, margins.bottom.points >= footerGap.points else {
                    throw PageStyleError.invalidValue("\(section.rawValue).gap")
                }
            }
            guard layout == .init() || style(of: section).hasRoomForText else { throw PageStyleError.noRoomForText }
        }

        guard (0...100_000).contains(numbering.start), numbering.style == .arabic || numbering.start > 0 else {
            throw PageStyleError.invalidValue("numbering.start")
        }
        guard chapterStart != .recto || sides == .double else { throw PageStyleError.invalidValue("chapterStart") }
        try check(headerGap, "headerGap", in: 0...margins.top.points)
        try check(footerGap, "footerGap", in: 0...margins.bottom.points)

        func words(_ text: String, _ part: String) throws {
            guard !text.isEmpty, text.count <= 200, !text.contains(where: \.isNewline) else {
                throw PageStyleError.invalidValue(part)
            }
        }
        func check(_ running: PageRunningText?, _ part: String) throws {
            guard let running else { return }
            guard running.verso == nil || sides == .double else { throw PageStyleError.invalidValue("\(part).verso") }
            for band in [running.recto, running.verso].compactMap({ $0 }) {
                for place in [band.inside, band.center, band.outside] where place.count > 8 {
                    throw PageStyleError.invalidValue(part)
                }
            }
            for case .text(let text) in running.contents { try words(text, "\(part).text") }
        }
        func check(_ watermark: PageWatermark?, _ part: String) throws {
            guard let watermark else { return }
            try words(watermark.text, "\(part).text")
            guard watermark.angle.isFinite, (-360...360).contains(watermark.angle) else {
                throw PageStyleError.invalidValue("\(part).angle")
            }
            guard (0...1).contains(watermark.opacity) else { throw PageStyleError.invalidValue("\(part).opacity") }
        }
        try check(header, "header")
        try check(footer, "footer")
        try check(watermark, "watermark")
        for (variant, part) in [(opener, "opener"), (blank, "blank")] {
            try check(variant.header.resolved(nil), "\(part).header")
            try check(variant.footer.resolved(nil), "\(part).footer")
            try check(variant.watermark.resolved(nil), "\(part).watermark")
        }
        var result = self
        result.formatVersion = max(formatVersion, neededFormatVersion)
        result.name = name
        return result
    }

    /// The page style as JSON, the format apps exchange.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// A page style read from JSON and validated.
    public static func decode(_ data: Data) throws -> PageStyle {
        try JSONDecoder().decode(PageStyle.self, from: data).validated()
    }

    /// A digest of the page style, for caches of paged output. Together with
    /// ``ResolvedTheme/styleIdentity`` it decides how a page looks.
    public func pageIdentity() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let style = try validated()
        var data = Data("page-style/\(style.formatVersion)\n".utf8)
        data.append(try encoder.encode(style))
        return SHA256Digest.hex(of: data)
    }

    /// The values the headers and footers need from the document.
    public var documentContents: Set<PageContent> {
        let texts = [
            header, footer, opener.header.resolved(nil), opener.footer.resolved(nil), blank.header.resolved(nil),
            blank.footer.resolved(nil),
        ]
        return Set(texts.flatMap { $0?.contents ?? [] }).intersection([.documentTitle, .author, .date])
    }
}

/// The page styles that come with the package.
public enum BuiltinPageStyles {
    private static let number = PageRunningText(PageBand(center: [.pageNumber]))

    /// A4, one side, the page number centered at the bottom.
    public static let a4Report = PageStyle(
        id: UUID(uuidString: "5B0B7B3E-0E0C-4C53-9E0B-6A2C1D7F4A01")!, revision: 1, origin: .builtin,
        name: "A4 Report", summary: "A4 on one side with a centered page number.", paper: .named(.a4),
        margins: PageMargins(top: .mm(25), bottom: .mm(25), inside: .mm(22), outside: .mm(22)), footer: number)

    /// US Letter, one side, the page number centered at the bottom.
    public static let letterReport = PageStyle(
        id: UUID(uuidString: "5B0B7B3E-0E0C-4C53-9E0B-6A2C1D7F4A02")!, revision: 1, origin: .builtin,
        name: "US Letter Report", summary: "US Letter on one side with a centered page number.",
        paper: .named(.letter),
        margins: PageMargins(top: .inch(1), bottom: .inch(1), inside: .inch(1), outside: .inch(1)), footer: number,
        headerGap: .inch(0.25), footerGap: .inch(0.25))

    /// A book on both sides, chapters on recto.
    public static let book = PageStyle(
        id: UUID(uuidString: "5B0B7B3E-0E0C-4C53-9E0B-6A2C1D7F4A03")!, revision: 1, origin: .builtin,
        name: "Book 170 × 240", summary: "A book on both sides with mirrored margins and chapters on recto.",
        paper: .custom(width: .mm(170), height: .mm(240)), sides: .double,
        margins: PageMargins(top: .mm(24), bottom: .mm(30), inside: .mm(20), outside: .mm(28)), chapterStart: .recto,
        header: PageRunningText(
            PageBand(outside: [.chapterTitle]), verso: PageBand(outside: [.documentTitle])),
        footer: PageRunningText(PageBand(outside: [.pageNumber])), headerGap: .mm(8), footerGap: .mm(10),
        cover: PageCover(background: .accent, foreground: .paper),
        opener: PageVariant(header: .remove, footer: .value(number)))

    public static let all = [a4Report, letterReport, book]

    /// The page style a document names, by ID or by name (ignoring case).
    public static func style(named name: String?) -> PageStyle? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        if let id = UUID(uuidString: name) { return all.first { $0.id == id } }
        return all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}
