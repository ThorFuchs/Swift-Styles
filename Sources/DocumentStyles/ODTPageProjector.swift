import Foundation

/// A page style as the parts of an OpenDocument text.
///
/// The parts belong to a document that something else writes: its text,
/// styles and package. The writer
///
/// 1. puts ``automaticStyles`` in `office:automatic-styles` and
///    ``masterStyles`` in `office:master-styles` of `styles.xml`,
/// 2. adds ``pictures`` to the package and its manifest,
/// 3. gives the paragraph that starts a part of the document a style with the
///    `style:master-page-name` of that part. This starts a new page.
public struct ODTPageParts: Equatable, Sendable {
    public struct Picture: Equatable, Sendable {
        /// The path in the package.
        public let path: String
        public let mediaType: String
        public let data: Data
    }

    /// Page layouts and the paragraph and text styles of the headers.
    public let automaticStyles: String
    public let masterStyles: String
    public let pictures: [Picture]
    /// The master page of the cover, which comes first.
    public let coverMaster: String
    /// The master page of the first paragraph after the cover, or of the
    /// document if it has no cover, unless that starts a chapter.
    public let textMaster: String
    /// The master page of a heading that starts a chapter, or `nil` if
    /// chapters run on.
    public let chapterMaster: String?
    /// The master pages of landscape parts and indexes, and those of parts
    /// that start with the heading of a chapter.
    let sectionMasters: [PageSection: (plain: String, chapter: String)]
    /// The master page of text that goes on after a landscape part or index.
    public let continuationMaster: String
    /// The `style:page-number` of the document's first paragraph, or `nil` if
    /// it is 1.
    public let firstPageNumber: Int?
    /// The color of all text on the cover, as `#RRGGBB`.
    public let coverTextColor: String
    /// The width of a column of text, in points.
    public let columnWidth: Double
    /// What a word processor shows differently.
    public let losses: [PageTargetLoss]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]

    /// The master page of a landscape part or an index.
    public func master(of section: PageSection, startsChapter: Bool = false) -> String {
        let masters = sectionMasters[section]!
        return startsChapter ? masters.chapter : masters.plain
    }

    public static func == (a: ODTPageParts, b: ODTPageParts) -> Bool {
        a.automaticStyles == b.automaticStyles && a.masterStyles == b.masterStyles && a.pictures == b.pictures
            && a.coverMaster == b.coverMaster && a.textMaster == b.textMaster && a.chapterMaster == b.chapterMaster
            && a.firstPageNumber == b.firstPageNumber && a.coverTextColor == b.coverTextColor
            && a.columnWidth == b.columnWidth && a.losses == b.losses && a.diagnostics == b.diagnostics
    }
}

/// Turns a page style into the parts of an OpenDocument text. The names of
/// chapters and sections in headers come from the `text:h` elements of their
/// outline level.
public enum ODTPageProjector {
    public static func parts(
        for style: PageStyle, theme: ResolvedTheme, info: PageDocumentInfo = .init(), mode: ThemeMode = .light
    ) throws -> ODTPageParts {
        var writer = Writer(office: OfficePage(style: try style.validated(), theme: theme, info: info, mode: mode))
        return writer.write()
    }

    private struct Writer {
        var office: OfficePage
        var style: PageStyle { office.style }
        var layouts = ""
        var masters = ""
        var pictures: [ODTPageParts.Picture] = []

        init(office: OfficePage) { self.office = office }

        mutating func write() -> ODTPageParts {
            let double = style.sides == .double
            let usage = double ? "mirrored" : "all"
            let recto = style.chapterStart == .recto
            page("Cover", usage: "all", kind: "cover", margins: style.cover.margins ?? style.margins, columns: 1)
            page(
                "Text", usage: usage, kind: "base", margins: style.margins, columns: style.columns.count,
                header: style.header, footer: style.footer, watermark: style.watermark)
            if recto {
                page(
                    "Start", usage: "right", kind: "base", margins: style.margins, columns: style.columns.count,
                    header: style.header, footer: style.footer, watermark: style.watermark)
            }
            let opens = style.chapterStart != .running
            if opens { chapter("Chapter", usage: usage) }
            var paragraphs = paragraphs("")
            var masters: [PageSection: (plain: String, chapter: String)] = [:]
            let base = style
            for section in PageSection.allCases {
                let name = section.rawValue.capitalized
                office.style = base.style(of: section)
                page(
                    name, usage: usage, kind: "base", margins: style.margins, columns: style.columns.count,
                    header: style.header, footer: style.footer, watermark: style.watermark, section: name)
                if opens { chapter(name + "Chapter", usage: usage, section: name) }
                paragraphs += self.paragraphs(name)
                masters[section] = ("PageStyle\(name)", "PageStyle\(name)" + (opens ? "Chapter" : ""))
            }
            office.style = base
            return ODTPageParts(
                automaticStyles: layouts + paragraphs + texts(), masterStyles: self.masters, pictures: pictures,
                coverMaster: "PageStyleCover", textMaster: recto ? "PageStyleStart" : "PageStyleText",
                chapterMaster: opens ? "PageStyleChapter" : nil,
                sectionMasters: masters, continuationMaster: "PageStyleText",
                firstPageNumber: style.numbering.start == 1 ? nil : style.numbering.start,
                coverTextColor: office.colors["cover-text"]!, columnWidth: office.columnWidth,
                losses: office.losses(.libreOffice), diagnostics: office.palette.diagnostics())
        }

        /// The first page of a chapter, in the text or in a section.
        mutating func chapter(_ name: String, usage: String, section: String = "") {
            page(
                name, usage: style.chapterStart == .recto ? "right" : usage, kind: "opener", margins: style.margins,
                columns: style.columns.count, header: style.opener.header.resolved(style.header),
                footer: style.opener.footer.resolved(style.footer),
                watermark: style.opener.watermark.resolved(style.watermark), section: section)
        }

        /// A page layout and the master page that uses it.
        mutating func page(
            _ name: String, usage: String, kind: String, margins: PageMargins, columns: Int,
            header: PageRunningText? = nil, footer: PageRunningText? = nil, watermark: PageWatermark? = nil,
            section: String = ""
        ) {
            let size = style.pageSize
            let right = style.bindsRight(page: 1)
            let header = header.flatMap { $0.contents.isEmpty ? nil : $0 }
            let footer = footer.flatMap { $0.contents.isEmpty ? nil : $0 }
            // The margins of OpenDocument end at the header and the footer.
            let headerHeight = office.lineHeight(.pageHeader)
            let footerHeight = office.lineHeight(.pageFooter)
            let top = header == nil ? margins.top.points : margins.top.points - office.headerGap - headerHeight
            let bottom = footer == nil ? margins.bottom.points : margins.bottom.points - office.footerGap - footerHeight
            var layout =
                "<style:page-layout style:name=\"PageStyle\(name)Layout\" style:page-usage=\"\(usage)\">"
                + "<style:page-layout-properties fo:page-width=\"\(points(size.width.points))\" "
                + "fo:page-height=\"\(points(size.height.points))\" "
                + "style:print-orientation=\"\(size.width.points > size.height.points ? "landscape" : "portrait")\" "
                + "fo:margin-top=\"\(points(max(top, 0)))\" fo:margin-bottom=\"\(points(max(bottom, 0)))\" "
                + "fo:margin-left=\"\(points((right ? margins.outside : margins.inside).points))\" "
                + "fo:margin-right=\"\(points((right ? margins.inside : margins.outside).points))\" "
            if let watermark {
                let picture = office.picture(watermark, paper: office.colors[kind]!)
                let data = Data(picture.utf8)
                let path: String
                if let known = pictures.first(where: { $0.data == data }) {
                    path = known.path
                } else {
                    path = "Pictures/page-\(pictures.count + 1).svg"
                    pictures.append(.init(path: path, mediaType: "image/svg+xml", data: data))
                }
                layout +=
                    "draw:background-size=\"full\"><style:background-image xlink:href=\"\(path)\" xlink:type=\"simple\" "
                    + "xlink:actuate=\"onLoad\" style:repeat=\"stretch\"/>"
            } else {
                let color = office.colors[kind]!
                layout +=
                    "fo:background-color=\"\(color)\" draw:fill=\"solid\" draw:fill-color=\"\(color)\" "
                    + "draw:background-size=\"full\">"
            }
            if columns > 1 {
                layout +=
                    "<style:columns fo:column-count=\"\(columns)\" fo:column-gap=\"\(points(style.columns.gap.points))\"/>"
            }
            layout += "</style:page-layout-properties>"
            if header != nil {
                layout +=
                    "<style:header-style><style:header-footer-properties svg:height=\""
                    + "\(points(headerHeight + office.headerGap))\" fo:margin-bottom=\"\(points(office.headerGap))\" "
                    + "style:dynamic-spacing=\"false\"/></style:header-style>"
            }
            if footer != nil {
                layout +=
                    "<style:footer-style><style:header-footer-properties svg:height=\""
                    + "\(points(footerHeight + office.footerGap))\" fo:margin-top=\"\(points(office.footerGap))\" "
                    + "style:dynamic-spacing=\"false\"/></style:footer-style>"
            }
            layouts += layout + "</style:page-layout>"

            let next = name == "Text" || name == section ? "" : " style:next-style-name=\"PageStyle\(section.isEmpty ? "Text" : section)\""
            masters +=
                "<style:master-page style:name=\"PageStyle\(name)\" style:page-layout-name=\"PageStyle\(name)Layout\"\(next)>"
            for (part, running) in [("header", header), ("footer", footer)] {
                guard let running else { continue }
                masters += "<style:\(part)>\(paragraph(running, part: part, page: 1, section: section))</style:\(part)>"
                if style.sides == .double {
                    masters += "<style:\(part)-left>\(paragraph(running, part: part, page: 2, section: section))</style:\(part)-left>"
                }
            }
            masters += "</style:master-page>"
        }

        /// One line with tab stops in the middle and at the right.
        func paragraph(_ running: PageRunningText, part: String, page: Int, section: String) -> String {
            let places = office.places(running, page: page) ?? []
            var result = "<text:p text:style-name=\"PageStyle\(part.capitalized)\(section)\">"
            for (index, contents) in places.enumerated() {
                if index > 0, places[index...].contains(where: { !$0.isEmpty }) { result += "<text:tab/>" }
                result += contents.map { content($0, part: part) }.joined()
            }
            return result + "</text:p>"
        }

        func content(_ content: PageContent, part: String) -> String {
            let format =
                switch style.numbering.style {
                case .arabic: "1"
                case .lowerRoman: "i"
                case .upperRoman: "I"
                }
            func number(_ field: String) -> String {
                "<text:span text:style-name=\"PageStyle\(part.capitalized)Number\">\(field)</text:span>"
            }
            switch content {
            case .documentTitle: return words(office.info.title)
            case .author: return words(office.info.author)
            case .date: return words(office.info.date)
            case .text(let text): return words(text)
            case .chapterTitle: return chapter(office.chapterLevel)
            case .sectionTitle: return office.chapterLevel < 6 ? chapter(office.chapterLevel + 1) : ""
            case .pageNumber:
                return number(
                    "<text:page-number text:select-page=\"current\" style:num-format=\"\(format)\">1</text:page-number>")
            case .pageCount: return number("<text:page-count style:num-format=\"\(format)\">1</text:page-count>")
            }
        }

        func chapter(_ level: Int) -> String {
            "<text:chapter text:display=\"name\" text:outline-level=\"\(level)\"></text:chapter>"
        }

        /// Text whose spaces all stay: OpenDocument drops one at an edge and
        /// joins several.
        func words(_ text: String?) -> String {
            guard let text else { return "" }
            return OfficePage.xml(text).replacingOccurrences(of: "  ", with: "<text:s text:c=\"2\"/>")
                .replacingOccurrences(of: "^ | $", with: "<text:s/>", options: .regularExpression)
        }

        /// The tab stops belong to the width of the text, so each section has its own.
        func paragraphs(_ section: String) -> String {
            ["header", "footer"].map { part in
                let role: DocumentStyleRole = part == "header" ? .pageHeader : .pageFooter
                return "<style:style style:name=\"PageStyle\(part.capitalized)\(section)\" style:family=\"paragraph\">"
                    + "<style:paragraph-properties fo:margin=\"0pt\" fo:text-indent=\"0pt\" fo:text-align=\"start\" "
                    + "fo:line-height=\"\(points(office.lineHeight(role)))\"><style:tab-stops>"
                    + "<style:tab-stop style:position=\"\(points(office.textWidth / 2))\" style:type=\"center\"/>"
                    + "<style:tab-stop style:position=\"\(points(office.textWidth))\" style:type=\"right\"/>"
                    + "</style:tab-stops></style:paragraph-properties>\(look(role, part))</style:style>"
            }.joined()
        }

        func texts() -> String {
            ["header", "footer"].map { part in
                "<style:style style:name=\"PageStyle\(part.capitalized)Number\" style:family=\"text\">"
                    + "\(look(.pageNumber, part))</style:style>"
            }.joined()
        }

        func look(_ role: DocumentStyleRole, _ part: String) -> String {
            let look = office.look(role, in: part)
            return "<style:text-properties fo:font-family=\"\(OfficePage.xml("'\(look.font.filter { $0 != "'" })'"))\" "
                + "fo:font-size=\"\(points(look.size))\" fo:font-weight=\"\(look.bold ? "bold" : "normal")\" "
                + "fo:font-style=\"\(look.italic ? "italic" : "normal")\" fo:color=\"\(look.color)\"/>"
        }

        func points(_ value: Double) -> String { TypstThemeProjector.number(value) + "pt" }
    }
}

extension OfficePage {
    /// A page with its color and watermark, as an SVG picture.
    func picture(_ watermark: PageWatermark, paper: String) -> String {
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
        let width = style.pageSize.width.points
        let height = style.pageSize.height.points
        let look = look(.pageWatermark, in: "watermark")
        let size = watermarkSize(watermark)
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(number(width))pt\" height=\"\(number(height))pt\" "
            + "viewBox=\"0 0 \(number(width)) \(number(height))\">"
            + "<rect width=\"\(number(width))\" height=\"\(number(height))\" fill=\"\(paper)\"/>"
            + "<text x=\"\(number(width / 2))\" y=\"\(number(height / 2 + size * 0.35))\" text-anchor=\"middle\" "
            + "transform=\"rotate(\(number(-watermark.angle)) \(number(width / 2)) \(number(height / 2)))\" "
            + "fill=\"\(look.color)\" fill-opacity=\"\(number(watermark.opacity))\" font-size=\"\(number(size))\" "
            + "font-family=\"\(Self.xml(look.font))\" font-weight=\"\(look.bold ? 700 : 400)\" "
            + "font-style=\"\(look.italic ? "italic" : "normal")\">\(Self.xml(watermark.text))</text></svg>"
    }
}
