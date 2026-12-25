// SPDX-License-Identifier: Apache-2.0
// Writes one folder per case with an unpacked Word document, an unpacked OpenDocument text and main.html. The sample
// uses the styles of Docs/OfficeElements.md, and the two writers below follow the rules given there.
import DocumentStyles
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("usage: office-theme <out-dir>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

// Scripts/check-office-theme.py looks for these fonts and colors.
let theme = try ResolvedTheme(
    StyleTheme(
        name: "Check",
        fonts: [
            ThemeFont(id: "font/text", label: "Text", family: "DejaVu Sans", fallback: .sansSerif),
            ThemeFont(id: "font/heading", label: "Heading", family: "Liberation Serif", fallback: .serif),
            ThemeFont(id: "font/code", label: "Code", family: "Liberation Mono", fallback: .monospace),
        ],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#FBFAF7", dark: "#101818"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#22302F", dark: "#E6ECEB"),
            ThemeColor(id: "color/accent", label: "Accent", light: "#0B5C63", dark: "#6CC5CC"),
            ThemeColor(id: "color/marker", label: "Marker", light: "#A03010", dark: "#FFB090"),
            ThemeColor(id: "color/keyword", label: "Keyword", light: "#A00060", dark: "#FF90D0"),
            ThemeColor(id: "color/title", label: "Title", light: "#5030A0", dark: "#C0B0FF"),
        ],
        surfaces: [
            ThemeSurface(id: "surface/quote", label: "Quote", light: "#D5E8E6", dark: "#18403F"),
            ThemeSurface(id: "surface/code", label: "Code", light: "#E9E4D8", dark: "#33302A"),
            ThemeSurface(id: "surface/alert", label: "Alert", light: "#F6E3C5", dark: "#453414"),
        ],
        scales: [
            ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
            ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 3),
            ThemeScale(id: "scale/pad", label: "Padding", kind: .spacing, value: 12),
            ThemeScale(id: "scale/wide", label: "Wide", kind: .spacing, value: 28),
        ],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/text", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ThemeRoleStyle(
                role: .h1, fontRef: "font/heading", foregroundRef: "color/accent", text: .init(weight: .semibold)),
            ThemeRoleStyle(role: .strong, foregroundRef: "color/accent"),
            ThemeRoleStyle(
                role: .quote, surfaceRef: "surface/quote",
                layout: .init(before: .token("scale/wide"), after: .token("scale/wide")),
                box: .init(
                    paddingInline: .token("scale/pad"),
                    borderStart: .line(width: "scale/line", color: "color/accent", style: .solid))),
            ThemeRoleStyle(role: .code, fontRef: "font/code", surfaceRef: "surface/code"),
            ThemeRoleStyle(role: .codeKeyword, foregroundRef: "color/keyword", text: .init(weight: .bold)),
            ThemeRoleStyle(role: .codeComment, text: .init(slant: .italic)),
            ThemeRoleStyle(role: .inlineCode, fontRef: "font/code", surfaceRef: "surface/code"),
            ThemeRoleStyle(role: .alertWarning, surfaceRef: "surface/alert"),
            ThemeRoleStyle(role: .tableHeaderRow, surfaceRef: "surface/quote"),
            ThemeRoleStyle(role: .checkedMarker, foregroundRef: "color/accent"),
            ThemeRoleStyle(role: .unorderedMarker, foregroundRef: "color/marker", marker: .square),
            ThemeRoleStyle(role: .orderedMarker, foregroundRef: "color/marker", marker: .lowerRoman),
            ThemeRoleStyle(role: .documentTitle, foregroundRef: "color/title", layout: .init(alignment: .center)),
            ThemeRoleStyle(role: .documentSubtitle, layout: .init(alignment: .center)),
            ThemeRoleStyle(
                role: .documentByline, layout: .init(alignment: .center, after: .token("scale/wide"))),
            ThemeRoleStyle(role: .contentsTitle, foregroundRef: "color/title"),
            ThemeRoleStyle(role: .contentsChapter, foregroundRef: "color/title"),
            ThemeRoleStyle(role: .contentsEntry, layout: .init(indent: .token("scale/wide"))),
        ]))

/// Words and the styles they have, by the IDs of the character styles.
struct Words {
    var text: String
    var styles: [String] = []
}

indirect enum Block {
    case heading(Int, [Words])
    case text([Words])
    case quote([String])
    case alert(String, [String])
    case code([Words])
    case list(ordered: Bool, [(text: String, inner: Block?)])
    case tasks([(done: Bool, text: String)])
    case table([[String]])
    case rule
    case figure(String, caption: String)
    case title(String, subtitle: String, byline: String)
    case contents(String, [(level: Int, text: String)])
}

let words = [
    Words(text: "Text with "), Words(text: "strong", styles: ["Strong"]), Words(text: ", "),
    Words(text: "emphasis", styles: ["Emphasis"]), Words(text: ", "),
    Words(text: "both", styles: ["Strong", "Emphasis"]), Words(text: ", "),
    Words(text: "struck", styles: ["Strikethrough"]), Words(text: ", "),
    Words(text: "linked", styles: ["Hyperlink"]), Words(text: " and "), Words(text: "let code", styles: ["InlineCode"]),
    Words(text: " words, and enough of them that the paragraph runs over the end of its first line."),
]
let sample: [Block] =
    [.heading(1, [Words(text: "Title with "), Words(text: "strong", styles: ["Strong"]), Words(text: " words")]), .text(words), .text(words)]
    + (2...6).map { .heading($0, [Words(text: "Level \($0)")]) } + [
        .text(words), .quote(["First quoted words.", "Second quoted words."]), .text(words),
    ] + ["note", "tip", "important", "warning", "caution"].map { .alert($0, ["Alert text.", "More text."]) } + [
        .code(
            (1...4).flatMap {
                [Words(text: "code", styles: ["CodeKeyword"]), Words(text: " \($0) { } "),
                    Words(text: "// remark", styles: ["CodeComment"]), Words(text: $0 == 4 ? "" : "\n")]
            }),
        .list(
            ordered: false,
            [("bullet-one", nil), ("bullet-two", .list(ordered: false, [("inner-one", nil), ("inner-two", nil)])), ("bullet-three", nil)]),
        .list(ordered: true, (1...12).map { ("entry-\($0)", nil) }), .tasks([(true, "Done"), (false, "Open")]), .rule,
        .table([["Name", "Number"]] + (1...4).map { ["row-\($0)", "\($0)"] }), .figure("Picture", caption: "Caption"),
        .text([Words(text: "Last words.")]),
        .title("Sample-title", subtitle: "Sample-subtitle", byline: "Sample-byline"),
        .contents("Contents-title", [(1, "chapter-one"), (2, "section-one"), (2, "section-two"), (3, "part-one"), (1, "chapter-two")]),
    ]

func save(_ folder: String, _ files: [String: String]) throws {
    for (name, content) in files {
        let url = out.appendingPathComponent(folder).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
    }
}

/// The words of a block of lines with an element for each line break.
func broken(_ text: String, _ separator: String) -> String { text.replacingOccurrences(of: "\n", with: separator) }

// MARK: Word

func docx(_ theme: DOCXThemeParts) -> [String: String] {
    let layout = theme.layout
    func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }
    func run(_ words: Words) -> String {
        // One character style stands for all roles of the words, in the order of the document.
        let id = ["Strong", "Emphasis", "Strikethrough", "Hyperlink", "InlineCode"].filter(words.styles.contains).joined()
        let style = id.isEmpty ? (words.styles.first ?? "") : id
        return "<w:r>\(style.isEmpty ? "" : "<w:rPr><w:rStyle w:val=\"\(style)\"/>\(theme.directProperties[style] ?? "")</w:rPr>")"
            + "<w:t xml:space=\"preserve\">\(broken(words.text, "</w:t><w:br/><w:t xml:space=\"preserve\">"))</w:t></w:r>"
    }
    func paragraph(_ style: String, _ words: [Words], _ properties: String = "", before: Double? = nil, after: Double? = nil, indent: String = "") -> String {
        var spacing = ""
        if let before { spacing += " w:before=\"\(twips(before))\"" }
        if let after { spacing += " w:after=\"\(twips(after))\"" }
        return "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(properties)\(spacing.isEmpty ? "" : "<w:spacing\(spacing)/>")\(indent)</w:pPr>"
            + words.map(run).joined() + "</w:p>\n"
    }
    /// The space before and after the style belongs to the first and the last paragraph.
    func box(_ paragraphs: [(style: String, text: String)]) -> String {
        paragraphs.enumerated().map { index, part in
            paragraph(
                part.style, [Words(text: part.text)], before: index == 0 ? nil : 0,
                after: index == paragraphs.count - 1 ? nil : layout.paragraphGap)
        }.joined()
    }
    var numbering = ""
    var lists = 0
    func number(_ ordered: Bool, left: Double) -> Int {
        let list = ordered ? theme.orderedList : theme.unorderedList
        let place = ordered ? layout.orderedList : layout.unorderedList
        lists += 1
        numbering +=
            "<w:abstractNum w:abstractNumId=\"\(lists)\"><w:multiLevelType w:val=\"singleLevel\"/><w:lvl w:ilvl=\"0\">"
            + "<w:start w:val=\"1\"/><w:numFmt w:val=\"\(list.format)\"/><w:suff w:val=\"\(list.suffix)\"/>"
            + "<w:lvlText w:val=\"\(list.text)\(ordered ? "." : "")\"/><w:lvlJc w:val=\"\(list.justification)\"/>"
            + "<w:pPr><w:ind w:left=\"\(twips(left))\" w:hanging=\"\(twips(place.hanging))\"/></w:pPr>\(list.runProperties)</w:lvl></w:abstractNum>\n"
        return lists
    }
    func write(_ block: Block, left: Double = 0) -> String {
        switch block {
        case .heading(let level, let words): return paragraph("Heading\(level)", words)
        case .text(let words): return paragraph("Normal", words)
        case .quote(let texts): return box(texts.map { ("Quote", $0) })
        case .alert(let kind, let texts):
            let style = "Alert" + kind.capitalized
            return box([(style + "Title", kind.capitalized)] + texts.map { (style, $0) })
        case .code(let words): return paragraph("Code", words)
        case .list(let ordered, let items):
            let place = ordered ? layout.orderedList : layout.unorderedList
            let number = number(ordered, left: left + place.indent)
            var result = ""
            for (index, item) in items.enumerated() {
                let isInner = left > 0
                let before = index == 0 ? (isInner ? place.innerBefore : place.before) : layout.itemSpacing
                result += paragraph(
                    "ListItem", [Words(text: item.text)],
                    "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"\(number)\"/></w:numPr>", before: before,
                    after: index == items.count - 1 && !isInner ? place.after : 0)
                if let inner = item.inner { result += write(inner, left: left + place.indent) }
            }
            return result
        case .tasks(let items):
            let place = layout.unorderedList
            return items.enumerated().map { index, item in
                paragraph(
                    "TaskItem",
                    [Words(text: item.done ? "☒" : "☐", styles: [item.done ? "CheckedMarker" : "UncheckedMarker"]), Words(text: " " + item.text)],
                    before: index == 0 ? place.before : layout.taskItemSpacing, after: index == items.count - 1 ? place.after : 0,
                    indent: "<w:ind w:left=\"\(twips(place.indent))\"/>")
            }.joined()
        case .rule: return paragraph("Rule", [])
        case .table(let rows):
            let width = 4500
            // Tables have no space around them, so an empty paragraph makes it.
            func space(_ points: Double) -> String {
                points < 1 ? "" : "<w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"\(twips(points))\" w:lineRule=\"exact\"/></w:pPr></w:p>\n"
            }
            return space(layout.tableBefore - layout.paragraphGap)
                + "<w:tbl><w:tblPr><w:tblStyle w:val=\"Grid\"/><w:tblW w:w=\"\(2 * width)\" w:type=\"dxa\"/><w:tblLayout w:type=\"fixed\"/>"
                + "<w:tblLook w:val=\"0020\" w:firstRow=\"1\" w:lastRow=\"0\" w:firstColumn=\"0\" w:lastColumn=\"0\" w:noHBand=\"1\" w:noVBand=\"1\"/></w:tblPr>"
                + "<w:tblGrid><w:gridCol w:w=\"\(width)\"/><w:gridCol w:w=\"\(width)\"/></w:tblGrid>\n"
                + rows.enumerated().map { index, row in
                    "<w:tr>\(index == 0 ? "<w:trPr><w:tblHeader/></w:trPr>" : "")"
                        + row.map {
                            "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/></w:tcPr>"
                                + paragraph(index == 0 ? "TableHeader" : "TableText", [Words(text: $0)]) + "</w:tc>"
                        }.joined() + "</w:tr>\n"
                }.joined() + "</w:tbl>\n" + space(layout.tableAfter)
        case .title(let title, let subtitle, let byline):
            return paragraph("Title", [Words(text: title)]) + paragraph("Subtitle", [Words(text: subtitle)])
                + paragraph("Byline", [Words(text: byline)])
        case .contents(let title, let entries):
            // The styles know nothing of the page, so the writer sets the tab for the number at the end of the line.
            let tab = "<w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"9026\"/></w:tabs>"
            return paragraph("TOCHeading", [Words(text: title)])
                + entries.map {
                    paragraph("TOC\($0.level)", [Words(text: $0.text + "\t1")], tab)
                        .replacingOccurrences(of: "\t", with: "</w:t><w:tab/><w:t>")
                }.joined()
        case .figure(let text, let caption):
            return paragraph("Image", [Words(text: text)], after: 0) + paragraph("Caption", [Words(text: caption)])
        }
    }
    let body = sample.map { write($0) }.joined()
    let space = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\""
    let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    let package = "http://schemas.openxmlformats.org/package/2006"
    let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let type = "application/vnd.openxmlformats-officedocument.wordprocessingml"
    return [
        "[Content_Types].xml": header + "<Types xmlns=\"\(package)/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + [("document", "document.main"), ("styles", "styles"), ("settings", "settings"), ("numbering", "numbering")]
            .map { "<Override PartName=\"/word/\($0.0).xml\" ContentType=\"\(type).\($0.1)+xml\"/>" }.joined() + "</Types>",
        "_rels/.rels": header + "<Relationships xmlns=\"\(package)/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"word/document.xml\"/></Relationships>",
        "word/_rels/document.xml.rels": header + "<Relationships xmlns=\"\(package)/relationships\">"
            + ["styles", "settings", "numbering"].enumerated().map {
                "<Relationship Id=\"rId\($0.offset + 1)\" Type=\"\(office)/\($0.element)\" Target=\"\($0.element).xml\"/>"
            }.joined() + "</Relationships>",
        "word/document.xml": header + "<w:document \(space)>\(theme.background)<w:body>\n\(body)"
            + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\""
            + " w:left=\"1440\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>",
        "word/styles.xml": theme.styles,
        "word/settings.xml": header + "<w:settings \(space)>\(theme.settings)<w:compat><w:compatSetting w:name=\"compatibilityMode\""
            + " w:uri=\"http://schemas.microsoft.com/office/word\" w:val=\"15\"/></w:compat></w:settings>",
        "word/numbering.xml": header + "<w:numbering \(space)>\n\(numbering)"
            + (1...lists).map { "<w:num w:numId=\"\($0)\"><w:abstractNumId w:val=\"\($0)\"/></w:num>" }.joined() + "</w:numbering>",
    ]
}

// MARK: OpenDocument

func odt(_ theme: ODTThemeParts) -> [String: String] {
    let layout = theme.layout
    var automatic: [String] = []
    /// A style like another with its own space. LibreOffice takes one that sets only the space before as having none after.
    func style(_ parent: String, before: Double, after: Double) -> String {
        let rest =
            " style:family=\"paragraph\" style:parent-style-name=\"\(parent)\">"
            + "<style:paragraph-properties fo:margin-top=\"\(before)pt\" fo:margin-bottom=\"\(after)pt\"/></style:style>\n"
        let index = automatic.firstIndex(of: rest) ?? automatic.count
        if index == automatic.count { automatic.append(rest) }
        return "P\(index + 1)"
    }
    func span(_ words: Words) -> String {
        words.styles.reversed().reduce(broken(words.text, "<text:line-break/>")) {
            "<text:span text:style-name=\"\($1)\">\($0)</text:span>"
        }
    }
    func paragraph(_ name: String, _ words: [Words], space: (before: Double, after: Double)? = nil) -> String {
        "<text:p text:style-name=\"\(space.map { style(name, before: $0.before, after: $0.after) } ?? name)\">\(words.map(span).joined())</text:p>\n"
    }
    func box(_ paragraphs: [(style: String, text: String)]) -> String {
        paragraphs.enumerated().map { index, part in
            paragraph(
                part.style, [Words(text: part.text)],
                space: (
                    index == 0 ? layout.boxes[part.style]!.before : 0,
                    index == paragraphs.count - 1 ? layout.boxes[part.style]!.after : layout.paragraphGap
                ))
        }.joined()
    }
    var tables = 0
    func write(_ block: Block, isInner: Bool = false) -> String {
        switch block {
        case .heading(let level, let words):
            return "<text:h text:style-name=\"Heading\(level)\" text:outline-level=\"\(level)\">\(words.map(span).joined())</text:h>\n"
        case .text(let words): return paragraph("Normal", words)
        case .quote(let texts): return box(texts.map { ("Quote", $0) })
        case .alert(let kind, let texts):
            let style = "Alert" + kind.capitalized
            return box([(style + "Title", kind.capitalized)] + texts.map { (style, $0) })
        case .code(let words): return paragraph("Code", words)
        case .list(let ordered, let items):
            let place = ordered ? layout.orderedList : layout.unorderedList
            return "<text:list text:style-name=\"\(ordered ? "NumberDot" : "Bullet")\">"
                + items.enumerated().map { index, item in
                    let before = index == 0 ? (isInner ? place.innerBefore : place.before) : layout.itemSpacing
                    return "<text:list-item>"
                        + paragraph(
                            "ListItem", [Words(text: item.text)], 
                            space: (before, index == items.count - 1 && !isInner ? place.after : 0))
                        + (item.inner.map { write($0, isInner: true) } ?? "") + "</text:list-item>"
                }.joined() + "</text:list>\n"
        case .tasks(let items):
            let place = layout.unorderedList
            return "<text:list text:style-name=\"Task\">"
                + items.enumerated().map { index, item in
                    "<text:list-item>"
                        + paragraph(
                            "TaskItem",
                            [Words(text: item.done ? "☒" : "☐", styles: [item.done ? "CheckedMarker" : "UncheckedMarker"]), Words(text: " " + item.text)],
                            space: (index == 0 ? place.before : layout.taskItemSpacing, index == items.count - 1 ? place.after : 0))
                        + "</text:list-item>"
                }.joined() + "</text:list>\n"
        case .rule: return paragraph("Rule", [])
        case .table(let rows):
            tables += 1
            func row(_ cells: [String], header: Bool) -> String {
                "<table:table-row>"
                    + cells.map {
                        "<table:table-cell table:style-name=\"\(header ? "HeaderCell" : "BodyCell")\" office:value-type=\"string\">"
                            + paragraph(header ? "TableHeader" : "TableText", [Words(text: $0)]) + "</table:table-cell>"
                    }.joined() + "</table:table-row>\n"
            }
            return "<table:table table:name=\"Table\(tables)\" table:style-name=\"Table\"><table:table-column table:number-columns-repeated=\"2\"/>"
                + "<table:table-header-rows>\(row(rows[0], header: true))</table:table-header-rows>"
                + rows.dropFirst().map { row($0, header: false) }.joined() + "</table:table>\n"
        case .title(let title, let subtitle, let byline):
            return paragraph("Title", [Words(text: title)]) + paragraph("Subtitle", [Words(text: subtitle)])
                + paragraph("Byline", [Words(text: byline)])
        case .contents(let title, let entries):
            return paragraph("TOCHeading", [Words(text: title)])
                + entries.map { "<text:p text:style-name=\"Entry\($0.level)\">\($0.text)<text:tab/>1</text:p>\n" }.joined()
        case .figure(let text, let caption):
            return paragraph("Image", [Words(text: text)], space: (layout.boxes["Image"]!.before, 0)) + paragraph("Caption", [Words(text: caption)])
        }
    }
    let body = sample.map { write($0) }.joined()
    let names = [
        ("office", "office"), ("style", "style"), ("text", "text"), ("table", "table"), ("draw", "drawing"),
        ("fo", "xsl-fo-compatible"), ("svg", "svg-compatible"),
    ].map { "xmlns:\($0.0)=\"urn:oasis:names:tc:opendocument:xmlns:\($0.1):1.0\"" }.joined(separator: " ") + " office:version=\"1.4\""
    let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    let type = "application/vnd.oasis.opendocument.text"
    return [
        "mimetype": type,
        "META-INF/manifest.xml": header
            + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.4\">"
            + "<manifest:file-entry manifest:full-path=\"/\" manifest:version=\"1.4\" manifest:media-type=\"\(type)\"/>"
            + ["content", "styles", "settings"].map { "<manifest:file-entry manifest:full-path=\"\($0).xml\" manifest:media-type=\"text/xml\"/>" }
            .joined() + "</manifest:manifest>",
        "content.xml": header + "<office:document-content \(names)><office:automatic-styles>\n"
            + automatic.enumerated().map { "<style:style style:name=\"P\($0.offset + 1)\"\($0.element)" }.joined()
            // The styles know nothing of the page, so the writer sets the tab for the number at the end of the line.
            + (1...3).map {
                "<style:style style:name=\"Entry\($0)\" style:family=\"paragraph\" style:parent-style-name=\"TOC\($0)\"><style:paragraph-properties>"
                    + "<style:tab-stops><style:tab-stop style:position=\"15.92cm\" style:type=\"right\" style:leader-style=\"dotted\""
                    + " style:leader-text=\".\"/></style:tab-stops></style:paragraph-properties></style:style>\n"
            }.joined() + theme.tableStyles + "</office:automatic-styles><office:body><office:text>\n\(body)"
            + "</office:text></office:body></office:document-content>",
        "settings.xml": header + "<office:document-settings \(names) xmlns:config=\"urn:oasis:names:tc:opendocument:xmlns:config:1.0\""
            + " xmlns:ooo=\"http://openoffice.org/2004/office\"><office:settings>"
            + "<config:config-item-set config:name=\"ooo:configuration-settings\">\(theme.settings)</config:config-item-set>"
            + "</office:settings></office:document-settings>",
        "styles.xml": header + "<office:document-styles \(names)><office:styles>\n\(theme.styles)</office:styles>"
            + "<office:automatic-styles><style:page-layout style:name=\"Page\"><style:page-layout-properties fo:page-width=\"21cm\""
            + " fo:page-height=\"29.7cm\" fo:margin=\"1in\" \(theme.pageProperties)/></style:page-layout></office:automatic-styles>"
            + "<office:master-styles><style:master-page style:name=\"Standard\" style:page-layout-name=\"Page\"/></office:master-styles>"
            + "</office:document-styles>",
    ]
}

// MARK: HTML

func html(_ mode: ThemeMode) -> String {
    let elements = ["Strong": "strong", "Emphasis": "em", "Strikethrough": "del", "Hyperlink": "a", "InlineCode": "code"]
    func span(_ words: Words) -> String {
        words.styles.reversed().reduce(words.text) { text, style in
            // The words of code have a class: `CodeKeyword` is `code-keyword`.
            guard let element = elements[style] else {
                return "<span class=\"code-\(style.dropFirst(4).lowercased())\">\(text)</span>"
            }
            return "<\(element)>\(text)</\(element)>"
        }
    }
    func text(_ texts: [String]) -> String { texts.map { "<p>\($0)</p>" }.joined() }
    func write(_ block: Block) -> String {
        switch block {
        case .heading(let level, let words): return "<h\(level)>\(words.map(span).joined())</h\(level)>"
        case .text(let words): return "<p>\(words.map(span).joined())</p>"
        case .quote(let texts): return "<blockquote>\(text(texts))</blockquote>"
        case .alert(let kind, let texts):
            return "<div class=\"markdown-alert markdown-alert-\(kind)\"><p class=\"markdown-alert-title\">\(kind.capitalized)</p>\(text(texts))</div>"
        case .code(let words): return "<pre><code>\(words.map(span).joined())</code></pre>"
        case .list(let ordered, let items):
            let list = ordered ? "ol" : "ul"
            return "<\(list)>" + items.map { "<li>\($0.text)\($0.inner.map(write) ?? "")</li>" }.joined() + "</\(list)>"
        case .tasks(let items):
            return "<ul class=\"contains-task-list\">"
                + items.map {
                    "<li class=\"task-list-item\"><input class=\"task-list-item-checkbox\" type=\"checkbox\"\($0.done ? " checked" : "")> \($0.text)</li>"
                }.joined() + "</ul>"
        case .rule: return "<hr>"
        case .table(let rows):
            func row(_ cells: [String], _ cell: String) -> String { "<tr>" + cells.map { "<\(cell)>\($0)</\(cell)>" }.joined() + "</tr>" }
            return "<table><thead>\(row(rows[0], "th"))</thead><tbody>\(rows.dropFirst().map { row($0, "td") }.joined())</tbody></table>"
        case .title(let title, let subtitle, let byline):
            return "<p class=\"document-title\">\(title)</p><p class=\"document-subtitle\">\(subtitle)</p><p class=\"document-byline\">\(byline)</p>"
        case .contents(let title, let entries):
            var list = ""
            var level = 0
            for entry in entries {
                // A deeper level is a list inside the entry above it.
                if entry.level > level { list += "<ol>" } else { list += "</li>" }
                list += String(repeating: "</ol></li>", count: max(level - entry.level, 0))
                level = entry.level
                list += "<li><a class=\"\(level == 1 ? "contents-chapter" : "contents-entry")\" href=\"#\">\(entry.text)</a>"
            }
            list += "</li>" + String(repeating: "</ol></li>", count: level - 1) + "</ol>"
            return "<nav class=\"contents\"><p class=\"contents-title\">\(title)</p>\(list)</nav>"
        case .figure(let text, let caption): return "<figure>\(text)<figcaption>\(caption)</figcaption></figure>"
        }
    }
    // What a host brings along: the bar of quotes and alerts, and the lines of a table.
    let host =
        "body { margin: 1in; } main > :first-child { margin-top: 0; } blockquote, .markdown-alert { border-left: 2pt solid; margin-inline: 0; padding-left: 9pt; }"
        + " blockquote > :last-child, .markdown-alert > :last-child { margin-bottom: 0; } blockquote > :first-child { margin-top: 0; }"
        + " .markdown-alert-title { font-weight: bold; } table { border-collapse: collapse; width: 100%; } pre { padding: 6pt 9pt; }"
        + " th, td { border-bottom: 1px solid; padding: 4pt 5pt; text-align: left; } figure { text-align: center; } hr { border: 0; border-top: 1px solid; }"
    return "<!doctype html>\n<html lang=\"en\"><meta charset=\"utf-8\"><title>Check</title>\n<style>\(host)</style>\n"
        + "<style>\(CSSThemeProjector.stylesheet(for: theme, mode: mode))</style>\n<body><main>\n"
        + sample.map(write).joined(separator: "\n") + "\n</main></body></html>\n"
}

for mode in [ThemeMode.light, .dark] {
    let name = mode == .light ? "light" : "dark"
    try save("\(name)/docx", docx(DOCXThemeProjector.parts(for: theme, mode: mode)))
    try save("\(name)/odt", odt(ODTThemeProjector.parts(for: theme, mode: mode)))
    try save("\(name)/html", ["main.html": html(mode)])
}
