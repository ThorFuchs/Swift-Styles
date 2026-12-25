// SPDX-License-Identifier: Apache-2.0
// Small Word and OpenDocument texts around the parts of a page style.
import DocumentStyles
import Foundation

private let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

func docx(_ style: PageStyle, cover: String?, info: PageDocumentInfo, blocks: [Block]) throws -> [String: String] {
    let parts = try DOCXPageProjector.parts(for: style, theme: ResolvedTheme(BuiltinThemes.all[0]), info: info)
    func paragraph(_ text: String, style: String = "Normal", color: String? = nil, section: String = "") -> String {
        let look = color.map { "<w:rPr><w:color w:val=\"\($0)\"/></w:rPr>" } ?? ""
        return "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(section)</w:pPr><w:r>\(look)<w:t>\(text)</w:t></w:r></w:p>"
    }
    var body = ""
    var section: (kind: DOCXPageParts.Section, startsChapter: Bool)?
    var isFirst = true
    /// Ends the open section, in an empty paragraph without height, and starts another.
    func start(_ kind: DOCXPageParts.Section, startsChapter: Bool = false) {
        if let section {
            body += "<w:p><w:pPr><w:spacing w:after=\"0\" w:line=\"20\" w:lineRule=\"exact\"/>"
                + parts.sectionProperties(section.kind, isFirst: isFirst, startsChapter: section.startsChapter) + "</w:pPr></w:p>"
            isFirst = false
        }
        section = (kind, startsChapter)
    }
    if let cover {
        start(.cover)
        body += paragraph(cover, style: "Title", color: parts.coverTextColor)
    }
    /// The section that text needs when it comes next.
    var next: DOCXPageParts.Section? = .text
    func add(_ block: Block, inSection: Bool = false) {
        if case .section(let part, let blocks) = block {
            start(part == .landscape ? .landscape : .index, startsChapter: parts.chaptersAreSections && startsChapter(blocks, info))
            blocks.forEach { add($0, inSection: true) }
            next = .continuation
            return
        }
        if case .heading(info.chapterLevel, _) = block, parts.chaptersAreSections, !inSection {
            start(.chapter)
            next = nil
        } else if let kind = next, !inSection {
            start(kind)
            next = nil
        }
        switch block {
        case .heading(let level, let title): body += paragraph(title, style: "Heading\(level)")
        case .paragraphs(let count): body += String(repeating: paragraph(sample), count: count)
        case .line(let words): body += paragraph(words)
        case .pageBreak: body += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
        case .section: break
        }
    }
    blocks.forEach { add($0) }
    body += parts.sectionProperties(section!.kind, isFirst: isFirst, startsChapter: section!.startsChapter)

    let w = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\""
    let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let type = "application/vnd.openxmlformats-officedocument.wordprocessingml"
    var files = [
        "word/document.xml": xml + "<w:document \(w) xmlns:r=\"\(r)\">\(parts.background)<w:body>\(body)</w:body></w:document>",
        "word/settings.xml": xml + "<w:settings \(w)>\(parts.settings)<w:compat><w:compatSetting w:name=\"compatibilityMode\" "
            + "w:uri=\"http://schemas.microsoft.com/office/word\" w:val=\"15\"/></w:compat></w:settings>",
        "word/styles.xml": xml + "<w:styles \(w)><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"DejaVu Serif\" "
            + "w:hAnsi=\"DejaVu Serif\"/><w:sz w:val=\"20\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr>"
            + "<w:spacing w:after=\"120\"/></w:pPr></w:pPrDefault></w:docDefaults>"
            + "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
            + [("Title", "Title", 40), ("Heading1", "heading 1", 32), ("Heading2", "heading 2", 26)].map { id, name, size in
                "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/><w:pPr><w:keepNext/>"
                    + (id == "Title" ? "" : "<w:outlineLvl w:val=\"\(id.suffix(1) == "1" ? 0 : 1)\"/>")
                    + "</w:pPr><w:rPr><w:b/><w:sz w:val=\"\(size)\"/></w:rPr></w:style>"
            }.joined() + "</w:styles>",
        "_rels/.rels": xml + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(r)/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
        "word/_rels/document.xml.rels": xml
            + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(r)/styles\" Target=\"styles.xml\"/>"
            + "<Relationship Id=\"rId2\" Type=\"\(r)/settings\" Target=\"settings.xml\"/>"
            + parts.files.map {
                "<Relationship Id=\"\($0.relationshipID)\" Type=\"\(r)/\($0.kind.rawValue)\" Target=\"\($0.name)\"/>"
            }.joined() + "</Relationships>",
        "[Content_Types].xml": xml + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + ([("document", "document.main"), ("styles", "styles"), ("settings", "settings")].map { ("\($0.0).xml", $0.1) }
                + parts.files.map { ($0.name, $0.kind.rawValue) }).map {
                    "<Override PartName=\"/word/\($0.0)\" ContentType=\"\(type).\($0.1)+xml\"/>"
                }.joined() + "</Types>",
        "losses.txt": parts.losses.map { "\($0.part): \($0.reason)\n" }.joined(),
    ]
    for file in parts.files { files["word/\(file.name)"] = file.xml }
    return files
}

func odt(_ style: PageStyle, cover: String?, info: PageDocumentInfo, blocks: [Block]) throws -> [String: String] {
    let parts = try ODTPageProjector.parts(for: style, theme: ResolvedTheme(BuiltinThemes.all[0]), info: info)
    var body = ""
    var automatic = ""
    /// A paragraph style that starts a page with a master page.
    func starting(_ master: String, _ parent: String, color: String? = nil) -> String {
        let number = automatic.isEmpty ? parts.firstPageNumber.map { " style:page-number=\"\($0)\"" } ?? "" : ""
        let name = "Start\(automatic.components(separatedBy: "<style:style ").count)"
        automatic +=
            "<style:style style:name=\"\(name)\" style:family=\"paragraph\" style:parent-style-name=\"\(parent)\" "
            + "style:master-page-name=\"\(master)\"><style:paragraph-properties\(number)/>"
            + (color.map { "<style:text-properties fo:color=\"\($0)\"/>" } ?? "") + "</style:style>"
        return name
    }
    if let cover {
        body += "<text:p text:style-name=\"\(starting(parts.coverMaster, "Title", color: parts.coverTextColor))\">\(cover)</text:p>"
    }
    /// The master page for the next paragraph, if it starts a page.
    var next: String? = parts.textMaster
    func add(_ block: Block) {
        func name(_ style: String) -> String {
            defer { next = nil }
            return next.map { starting($0, style) } ?? style
        }
        switch block {
        case .heading(let level, let title):
            if level == info.chapterLevel, next == nil || next == parts.textMaster || next == parts.continuationMaster {
                next = parts.chapterMaster ?? next
            }
            body += "<text:h text:style-name=\"\(name("Heading\(level)"))\" text:outline-level=\"\(level)\">\(title)</text:h>"
        case .paragraphs(let count):
            for _ in 0..<count { body += "<text:p text:style-name=\"\(name("Body"))\">\(sample)</text:p>" }
        case .line(let words): body += "<text:p text:style-name=\"\(name("Body"))\">\(words)</text:p>"
        case .pageBreak: body += "<text:p text:style-name=\"Break\"/>"
        case .section(let section, let blocks):
            next = parts.master(of: section, startsChapter: startsChapter(blocks, info))
            blocks.forEach(add)
            next = parts.continuationMaster
        }
    }
    blocks.forEach(add)
    let namespaces = [
        "office", "text", "style", "table", "meta", "manifest",
    ].map { "xmlns:\($0)=\"urn:oasis:names:tc:opendocument:xmlns:\($0):1.0\"" }.joined(separator: " ")
        + " xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\""
        + " xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\""
        + " xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\""
        + " xmlns:xlink=\"http://www.w3.org/1999/xlink\" office:version=\"1.4\""
    let type = "application/vnd.oasis.opendocument.text"
    func entry(_ path: String, _ type: String) -> String {
        "<manifest:file-entry manifest:full-path=\"\(path)\" manifest:media-type=\"\(type)\"/>"
    }
    let headings = [("Title", 20), ("Heading1", 16), ("Heading2", 13)].map { name, size in
        "<style:style style:name=\"\(name)\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
            + "<style:paragraph-properties fo:keep-with-next=\"always\"/>"
            + "<style:text-properties fo:font-size=\"\(size)pt\" fo:font-weight=\"bold\"/></style:style>"
    }.joined()
    var files = [
        "mimetype": type,
        "META-INF/manifest.xml": xml
            + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.4\">"
            + entry("/", type) + entry("content.xml", "text/xml") + entry("styles.xml", "text/xml")
            + parts.pictures.map { entry($0.path, $0.mediaType) }.joined() + "</manifest:manifest>",
        "content.xml": xml + "<office:document-content \(namespaces)><office:automatic-styles>\(automatic)"
            + "</office:automatic-styles><office:body><office:text>\(body)</office:text></office:body></office:document-content>",
        "styles.xml": xml + "<office:document-styles \(namespaces)><office:styles>"
            + "<style:style style:name=\"Body\" style:family=\"paragraph\"><style:paragraph-properties fo:margin-bottom=\"6pt\"/>"
            + "<style:text-properties fo:font-family=\"'DejaVu Serif'\" fo:font-size=\"10pt\"/></style:style>\(headings)"
            + "<style:style style:name=\"Break\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
            + "<style:paragraph-properties fo:break-before=\"page\"/></style:style></office:styles>"
            + "<office:automatic-styles>\(parts.automaticStyles)</office:automatic-styles>"
            + "<office:master-styles>\(parts.masterStyles)</office:master-styles></office:document-styles>",
        "losses.txt": parts.losses.map { "\($0.part): \($0.reason)\n" }.joined(),
    ]
    for picture in parts.pictures { files[picture.path] = String(decoding: picture.data, as: UTF8.self) }
    return files
}
