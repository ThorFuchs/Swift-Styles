import Foundation

/// A page style as the parts of a Word document (WordprocessingML).
///
/// The parts belong to a document that something else writes: its body,
/// styles and package. The writer
///
/// 1. adds each of ``files`` to `word/`, with an override in
///    `[Content_Types].xml` and a relationship with its ID,
/// 2. puts ``background`` before `w:body` and ``settings`` first in
///    `w:settings`,
/// 3. ends each section with ``sectionProperties(_:isFirst:)``: in the last
///    paragraph's properties, or at the end of the body for the last one.
public struct DOCXPageParts: Equatable, Sendable {
    /// A header or footer.
    public struct File: Equatable, Sendable {
        public enum Kind: String, Sendable { case header, footer }
        public let kind: Kind
        /// The name in the folder `word`.
        public let name: String
        public let relationshipID: String
        public let xml: String
    }

    /// What a section holds.
    public enum Section: String, CaseIterable, Sendable {
        /// The cover, which comes first.
        case cover
        /// Text before the first chapter, or all of it if chapters run on.
        case text
        /// One chapter, if the page style starts chapters on a new page.
        case chapter
        /// A part on landscape pages.
        case landscape
        /// An index in columns.
        case index
        /// Text that goes on after a landscape part or an index.
        case continuation
    }

    public let files: [File]
    /// The element `w:background`, for `w:document`.
    public let background: String
    /// Elements for `w:settings`.
    public let settings: String
    /// Whether each chapter is a section of its own.
    public let chaptersAreSections: Bool
    /// The color of all text on the cover, as `RRGGBB`.
    public let coverTextColor: String
    /// The width of a column of text, in points.
    public let columnWidth: Double
    /// What Word shows differently.
    public let losses: [PageTargetLoss]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]

    let sections: [Section: String]
    /// The landscape part and the index if they start a chapter.
    let openers: [Section: String]
    let numbering: (format: String, start: Int)

    /// The element `w:sectPr` of a section.
    /// - Parameter isFirst: Whether the document starts with it. Page numbers
    ///   run on through the others.
    /// - Parameter startsChapter: Whether a landscape part or an index starts
    ///   with the heading of a chapter. The others don't need it.
    public func sectionProperties(_ section: Section, isFirst: Bool, startsChapter: Bool = false) -> String {
        let start = isFirst && numbering.start != 1 ? " w:start=\"\(numbering.start)\"" : ""
        return (startsChapter ? openers[section] ?? sections[section]! : sections[section]!).replacingOccurrences(
            of: "<w:pgNumType/>", with: "<w:pgNumType w:fmt=\"\(numbering.format)\"\(start)/>")
    }

    public static func == (a: DOCXPageParts, b: DOCXPageParts) -> Bool {
        a.files == b.files && a.background == b.background && a.settings == b.settings && a.sections == b.sections && a.openers == b.openers
            && a.numbering == b.numbering && a.coverTextColor == b.coverTextColor && a.losses == b.losses
            && a.diagnostics == b.diagnostics
    }
}

/// Turns a page style into the parts of a Word document.
///
/// The names of chapters and sections in headers come from the paragraphs with
/// the built-in styles `heading 1` to `heading 6`.
public enum DOCXPageProjector {
    public static func parts(
        for style: PageStyle, theme: ResolvedTheme, info: PageDocumentInfo = .init(), mode: ThemeMode = .light
    ) throws -> DOCXPageParts {
        var writer = Writer(office: OfficePage(style: try style.validated(), theme: theme, info: info, mode: mode))
        return writer.write()
    }

    private struct Writer {
        var office: OfficePage
        var style: PageStyle { office.style }
        var files: [DOCXPageParts.File] = []
        var shapes = 0

        init(office: OfficePage) { self.office = office }

        mutating func write() -> DOCXPageParts {
            var sections: [DOCXPageParts.Section: String] = [:]
            let double = style.sides == .double
            let recto = style.chapterStart == .recto
            // The cover's color is a picture in its header; its footer is empty.
            let cover = references(
                [("default", 1)] + (double ? [("even", 2)] : []), kind: "cover", header: nil, footer: nil, watermark: nil)
            sections[.cover] = section(
                cover, start: "nextPage", margins: style.cover.margins ?? style.margins, columns: 1, isCover: true)
            let text = references(
                [("default", 1)] + (double ? [("even", 2)] : []), kind: "base", header: style.header,
                footer: style.footer, watermark: style.watermark)
            let start = recto ? "oddPage" : "nextPage"
            sections[.text] = section(text, start: start, margins: style.margins, columns: style.columns.count)
            sections[.chapter] = chapter(text, start: start)
            sections[.continuation] = section(text, start: "nextPage", margins: style.margins, columns: style.columns.count)
            var openers: [DOCXPageParts.Section: String] = [:]
            let page = style
            for (name, part) in [(DOCXPageParts.Section.landscape, PageSection.landscape), (.index, .index)] {
                office.style = page.style(of: part)
                // The tab stops and the shapes behind the text belong to a page of one size.
                let isSame = style.paper == page.paper && style.orientation == page.orientation && style.margins == page.margins
                let references =
                    isSame
                    ? text
                    : references(
                        [("default", 1)] + (double ? [("even", 2)] : []), kind: "base", header: style.header,
                        footer: style.footer, watermark: style.watermark)
                sections[name] = section(references, start: "nextPage", margins: style.margins, columns: style.columns.count)
                openers[name] = chapter(references, start: start)
            }
            office.style = page
            let base = office.colors["base"]!.dropFirst()
            return DOCXPageParts(
                files: files, background: base == "FFFFFF" ? "" : "<w:background w:color=\"\(base)\"/>",
                settings: (base == "FFFFFF" ? "" : "<w:displayBackgroundShape/>")
                    + (double ? "<w:mirrorMargins/><w:evenAndOddHeaders/>" : ""),
                chaptersAreSections: style.chapterStart != .running,
                coverTextColor: String(office.colors["cover-text"]!.dropFirst()), columnWidth: office.columnWidth,
                losses: office.losses(.word), diagnostics: office.palette.diagnostics(), sections: sections, openers: openers,
                numbering: (numberFormat, style.numbering.start))
        }

        var numberFormat: String {
            switch style.numbering.style {
            case .arabic: "decimal"
            case .lowerRoman: "lowerRoman"
            case .upperRoman: "upperRoman"
            }
        }

        /// A section that starts a chapter. A first page has no even variant, so
        /// an opener on verso shows the recto band.
        mutating func chapter(_ text: String, start: String) -> String {
            guard style.chapterStart != .running, style.opener != PageVariant() else {
                return section(text, start: start, margins: style.margins, columns: style.columns.count)
            }
            let opener = references(
                [("first", 1)], kind: "opener", header: style.opener.header.resolved(style.header),
                footer: style.opener.footer.resolved(style.footer), watermark: style.opener.watermark.resolved(style.watermark))
            return section(opener + text, start: start, margins: style.margins, columns: style.columns.count, titlePage: true)
        }

        /// The header and footer files of a kind of page, and the elements
        /// that refer to them. A missing reference would repeat the previous
        /// section's, so empty ones are written too.
        mutating func references(
            _ types: [(String, Int)], kind: String, header: PageRunningText?, footer: PageRunningText?,
            watermark: PageWatermark?
        ) -> String {
            var result = ""
            for (type, page) in types {
                for (part, running) in [(DOCXPageParts.File.Kind.header, header), (.footer, footer)] {
                    let number = files.count + 1
                    let id = "rIdPage\(number)"
                    var runs = ""
                    if part == .header { runs = paper(kind) + (watermark.map { mark($0) } ?? "") }
                    let element = part == .header ? "hdr" : "ftr"
                    let xml =
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<w:\(element) \(Self.namespaces)>"
                        + paragraph(running, part: part, page: page, shapes: runs, isCover: kind == "cover") + "</w:\(element)>"
                    files.append(.init(kind: part, name: "page-\(part.rawValue)\(number).xml", relationshipID: id, xml: xml))
                    result += "<w:\(part.rawValue)Reference w:type=\"\(type)\" r:id=\"\(id)\"/>"
                }
            }
            return result
        }

        func section(
            _ references: String, start: String, margins: PageMargins, columns: Int, titlePage: Bool = false,
            isCover: Bool = false
        ) -> String {
            let size = style.pageSize
            let right = style.bindsRight(page: 1)
            let landscape = size.width.points > size.height.points ? " w:orient=\"landscape\"" : ""
            // The distances run from the edge of the paper to the header and the footer. The cover has
            // empty ones, which must not push its text down.
            let header = isCover ? 0 : max(margins.top.points - office.headerGap - office.lineHeight(.pageHeader), 0)
            let footer = isCover ? 0 : max(margins.bottom.points - office.footerGap - office.lineHeight(.pageFooter), 0)
            return "<w:sectPr>\(references)<w:type w:val=\"\(start)\"/>"
                + "<w:pgSz w:w=\"\(twips(size.width.points))\" w:h=\"\(twips(size.height.points))\"\(landscape)/>"
                + "<w:pgMar w:top=\"\(twips(margins.top.points))\" "
                + "w:right=\"\(twips((right ? margins.inside : margins.outside).points))\" "
                + "w:bottom=\"\(twips(margins.bottom.points))\" "
                + "w:left=\"\(twips((right ? margins.outside : margins.inside).points))\" "
                + "w:header=\"\(twips(header))\" w:footer=\"\(twips(footer))\" w:gutter=\"0\"/><w:pgNumType/>"
                + "<w:cols w:num=\"\(columns)\" w:space=\"\(twips(style.columns.gap.points))\"/>"
                + (titlePage ? "<w:titlePg/>" : "") + "</w:sectPr>"
        }

        /// One line with tab stops in the middle and at the right.
        func paragraph(
            _ running: PageRunningText?, part: DOCXPageParts.File.Kind, page: Int, shapes: String, isCover: Bool
        ) -> String {
            let role: DocumentStyleRole = part == .header ? .pageHeader : .pageFooter
            let width = office.textWidth
            // The gap to the text is part of the paragraph, because LibreOffice drops it on first pages otherwise.
            let before = part == .footer && !isCover ? Int(office.footerGap * 20) : 0
            let after = part == .header && !isCover ? Int(office.headerGap * 20) : 0
            let line = isCover ? 20 : twips(office.lineHeight(role))
            var runs = shapes
            if let places = office.places(running, page: page) {
                for (index, contents) in places.enumerated() {
                    if index > 0, places[index...].contains(where: { !$0.isEmpty }) { runs += "<w:r><w:tab/></w:r>" }
                    runs += contents.map { content(part.rawValue, $0, role: role) }.joined()
                }
            }
            return "<w:p><w:pPr><w:tabs><w:tab w:val=\"center\" w:pos=\"\(twips(width / 2))\"/>"
                + "<w:tab w:val=\"right\" w:pos=\"\(twips(width))\"/></w:tabs>"
                + "<w:spacing w:before=\"\(before)\" w:after=\"\(after)\" w:line=\"\(line)\" w:lineRule=\"exact\"/>"
                + "<w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/></w:pPr>\(runs)</w:p>"
        }

        func content(_ part: String, _ content: PageContent, role: DocumentStyleRole) -> String {
            let format =
                switch style.numbering.style {
                case .arabic: "Arabic"
                case .lowerRoman: "roman"
                case .upperRoman: "ROMAN"
                }
            switch content {
            case .documentTitle: return words(office.info.title, part, role)
            case .author: return words(office.info.author, part, role)
            case .date: return words(office.info.date, part, role)
            case .text(let text): return words(text, part, role)
            case .chapterTitle: return field("STYLEREF \"heading \(office.chapterLevel)\"", part, role)
            case .sectionTitle:
                return office.chapterLevel < 6 ? field("STYLEREF \"heading \(office.chapterLevel + 1)\"", part, role) : ""
            case .pageNumber: return field("PAGE", part, .pageNumber)
            case .pageCount: return field("NUMPAGES \\* \(format)", part, .pageNumber)
            }
        }

        func words(_ text: String?, _ part: String, _ role: DocumentStyleRole) -> String {
            guard let text else { return "" }
            return "<w:r>\(look(role, part))<w:t xml:space=\"preserve\">\(OfficePage.xml(text))</w:t></w:r>"
        }

        func field(_ code: String, _ part: String, _ role: DocumentStyleRole) -> String {
            let look = look(role, part)
            return "<w:r>\(look)<w:fldChar w:fldCharType=\"begin\"/></w:r>"
                + "<w:r>\(look)<w:instrText xml:space=\"preserve\"> \(OfficePage.xml(code)) </w:instrText></w:r>"
                + "<w:r>\(look)<w:fldChar w:fldCharType=\"separate\"/></w:r><w:r>\(look)<w:t></w:t></w:r>"
                + "<w:r>\(look)<w:fldChar w:fldCharType=\"end\"/></w:r>"
        }

        /// Run properties, in the order of the schema.
        func look(_ role: DocumentStyleRole, _ part: String) -> String {
            let look = office.look(role, in: part)
            let font = OfficePage.xml(look.font)
            let size = Int((look.size * 2).rounded())
            return "<w:rPr><w:rFonts w:ascii=\"\(font)\" w:hAnsi=\"\(font)\" w:cs=\"\(font)\"/>"
                + "<w:b w:val=\"\(look.bold ? 1 : 0)\"/><w:i w:val=\"\(look.italic ? 1 : 0)\"/>"
                + "<w:color w:val=\"\(look.color.dropFirst())\"/><w:sz w:val=\"\(size)\"/><w:szCs w:val=\"\(size)\"/></w:rPr>"
        }

        // MARK: Pictures behind the page

        /// Word prints the color of a page only if asked to, and has one for
        /// the whole document. A shape in the header prints always.
        mutating func paper(_ kind: String) -> String {
            let color = office.colors[kind]!
            guard color != "#FFFFFF" else { return "" }
            shapes += 1
            let size = style.pageSize
            return "<w:r><w:pict><v:rect id=\"PageStylePaper\(shapes)\" style=\"position:absolute;margin-left:0;margin-top:0;"
                + "width:\(number(size.width.points))pt;height:\(number(size.height.points))pt;z-index:-251658240;"
                + "mso-wrap-distance-left:0;mso-wrap-distance-right:0;mso-position-horizontal-relative:page;"
                + "mso-position-vertical-relative:page\" fillcolor=\"\(color)\" stroked=\"f\"/>"
                + "</w:pict></w:r>"
        }

        /// The shape that Word writes for its own watermarks.
        mutating func mark(_ watermark: PageWatermark) -> String {
            shapes += 1
            let look = office.look(.pageWatermark, in: "watermark")
            let size = office.watermarkSize(watermark)
            let width = size * CSSPageProjector.estimatedWidth(watermark.text)
            var rotation = -watermark.angle.truncatingRemainder(dividingBy: 360)
            if rotation < 0 { rotation += 360 }
            let type =
                "<v:shapetype id=\"_x0000_t136\" coordsize=\"21600,21600\" o:spt=\"136\" adj=\"10800\" "
                + "path=\"m@7,l@8,m@5,21600l@6,21600e\"><v:formulas><v:f eqn=\"sum #0 0 10800\"/><v:f eqn=\"prod #0 2 1\"/>"
                + "<v:f eqn=\"sum 21600 0 @1\"/><v:f eqn=\"sum 0 0 @2\"/><v:f eqn=\"sum 21600 0 @3\"/>"
                + "<v:f eqn=\"if @0 @3 0\"/><v:f eqn=\"if @0 21600 @1\"/><v:f eqn=\"if @0 0 @2\"/><v:f eqn=\"if @0 @4 21600\"/>"
                + "<v:f eqn=\"mid @5 @6\"/><v:f eqn=\"mid @8 @5\"/><v:f eqn=\"mid @7 @8\"/><v:f eqn=\"mid @6 @7\"/>"
                + "<v:f eqn=\"sum @6 0 @5\"/></v:formulas><v:path textpathok=\"t\" o:connecttype=\"custom\" "
                + "o:connectlocs=\"@9,0;@10,10800;@11,21600;@12,10800\" o:connectangles=\"270,180,90,0\"/>"
                + "<v:textpath on=\"t\" fitshape=\"t\"/><o:lock v:ext=\"edit\" text=\"t\" shapetype=\"t\"/></v:shapetype>"
            let weight = (look.bold ? "font-weight:bold;" : "") + (look.italic ? "font-style:italic;" : "")
            return "<w:r><w:pict>\(type)<v:shape id=\"PowerPlusWaterMarkObject\(shapes)\" type=\"#_x0000_t136\" "
                + "style=\"position:absolute;margin-left:0;margin-top:0;width:\(number(width))pt;height:\(number(size))pt;"
                + "rotation:\(number(rotation));z-index:-251657216;mso-position-horizontal:center;"
                + "mso-position-horizontal-relative:page;mso-position-vertical:center;mso-position-vertical-relative:page\" "
                + "fillcolor=\"\(look.color)\" stroked=\"f\"><v:fill opacity=\"\(number(watermark.opacity))\"/>"
                + "<v:textpath style=\"font-family:&quot;\(OfficePage.xml(look.font))&quot;;\(weight)font-size:1pt\" "
                + "string=\"\(OfficePage.xml(watermark.text))\"/></v:shape></w:pict></w:r>"
        }

        func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }

        static let namespaces =
            "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" "
            + "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" "
            + "xmlns:v=\"urn:schemas-microsoft-com:vml\" xmlns:o=\"urn:schemas-microsoft-com:office:office\""
    }
}
