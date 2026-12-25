// SPDX-License-Identifier: Apache-2.0
// A style as files for other programs: templates for word processors, style sheets and modules. The text
// styling comes from DocumentStyles' projectors; this file adds what turns their parts into something that
// opens by itself. Word and OpenDocument templates are ZIP archives. This package has no ZIP writer, so the
// host packs the listed parts.
import DesignTokensCore
import DocumentStyles
import Foundation

/// What a style can be exported as.
public enum StyleExportFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    /// The style itself, for another app or as a backup. The only format that opens again as a style.
    case styleDocument
    /// A template for Microsoft Word, `.dotx`.
    case word
    /// A template for LibreOffice and other OpenDocument programs, `.ott`.
    case openDocument
    case css, typst, latex
    /// The values as design tokens in the DTCG format 2025.10.
    case designTokens

    public var id: String { rawValue }

    /// The English name of the format.
    public var title: String {
        switch self {
        case .styleDocument: "Style"
        case .word: "Word Template"
        case .openDocument: "OpenDocument Template"
        case .css: "CSS"
        case .typst: "Typst"
        case .latex: "LaTeX"
        case .designTokens: "Design Tokens"
        }
    }

    /// The extension of the exported file, or of the main one in a folder.
    public var fileExtension: String {
        switch self {
        case .styleDocument: StyleDocument.fileExtension
        case .word: "dotx"
        case .openDocument: "ott"
        case .css: "css"
        case .typst: "typ"
        case .latex: "tex"
        case .designTokens: "tokens.json"
        }
    }

    /// Whether the export is one ZIP archive that the host packs.
    public var isArchive: Bool { self == .word || self == .openDocument }

    /// Whether a file holds only light or only dark colors, so that the mode has to be chosen.
    public var hasOneMode: Bool { isArchive }
}

public struct StyleExportOptions: Equatable, Sendable {
    /// The colors of a format with one mode, and those a Typst or LaTeX template starts with.
    public var mode: ThemeMode
    /// The page style to export, or `nil` for none.
    public var pageStyle: PageStyle?
    /// What headers and footers say about the document.
    public var info: PageDocumentInfo
    /// The element that holds the document in CSS.
    public var scope: String

    public init(mode: ThemeMode = .light, pageStyle: PageStyle? = nil, info: PageDocumentInfo = .init(), scope: String = "body") {
        self.mode = mode
        self.pageStyle = pageStyle
        self.info = info
        self.scope = scope
    }
}

/// A file of an export, or an entry of its archive.
public struct StyleExportFile: Equatable, Sendable {
    /// The path in the folder or archive, with `/` between its parts.
    public var path: String
    public var data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }

    init(_ path: String, _ text: String) { self.init(path: path, data: Data(text.utf8)) }
}

/// An exported style.
public struct StyleExport: Equatable, Sendable {
    /// Packs the entries of an archive in the given order. `mimetype` must stay first and uncompressed.
    public typealias Packer = @Sendable ([StyleExportFile]) throws -> Data

    public var format: StyleExportFormat
    /// A name without extension for the file or folder.
    public var name: String
    /// The files, or the entries of the archive in their order.
    public var files: [StyleExportFile]
    /// What the format shows differently, and what has to come from elsewhere.
    public var findings: [StyleDiagnostic]

    /// Whether the export is a folder with several files.
    public var isFolder: Bool { !format.isArchive && files.count > 1 }

    /// The name of the exported file or folder.
    public var fileName: String { isFolder ? name : "\(name).\(format.fileExtension)" }

    /// The one file of the export, or `nil` for a folder.
    public func fileData(pack: Packer) throws -> Data? {
        if format.isArchive { return try pack(files) }
        return isFolder ? nil : files.first?.data
    }
}

/// Exports a style.
///
/// ```swift
/// let export = try StyleExporter.export(style, as: .word, options: .init(pageStyle: style.pageStyle))
/// let data = try export.fileData { entries in try zip(entries) }
/// ```
public enum StyleExporter {
    public static func export(
        _ style: StyleDocument, as format: StyleExportFormat, options: StyleExportOptions = .init()
    ) throws -> StyleExport {
        let (style, compiled) = try style.checked()
        var writer = Writer(style: style, compiled: compiled, options: options)
        switch format {
        case .styleDocument: writer.add("\(StyleFileName.base(style.name)).\(StyleDocument.fileExtension)", try style.data())
        case .word: try writer.word()
        case .openDocument: try writer.openDocument()
        case .css: try writer.css()
        case .typst: try writer.typst()
        case .latex: try writer.latex()
        case .designTokens: try writer.designTokens()
        }
        if ![.styleDocument, .designTokens].contains(format) {
            writer.note("fonts-not-included", writer.compiled.theme.fontFamilies.joined(separator: ", "),
                        "fonts are named, not included; a program replaces one that isn't installed")
        }
        if let page = options.pageStyle, ![.styleDocument, .designTokens].contains(format) {
            for content in options.info.missing(for: page) {
                writer.note("page-text-missing", "\(content)", "headers and footers ask for it; its place stays empty")
            }
        }
        var seen = Set<StyleDiagnostic>()
        return StyleExport(
            format: format, name: StyleFileName.base(style.name), files: writer.files,
            findings: writer.findings.filter { seen.insert($0).inserted }.map {
                var finding = $0
                finding.target = format.rawValue
                return finding
            })
    }

    private struct Writer {
        let style: StyleDocument
        let compiled: CompiledStyleProject
        let options: StyleExportOptions
        var files: [StyleExportFile] = []
        var findings: [StyleDiagnostic] = []

        var theme: ResolvedTheme { compiled.resolved }

        init(style: StyleDocument, compiled: CompiledStyleProject, options: StyleExportOptions) {
            self.style = style
            self.compiled = compiled
            self.options = options
        }

        mutating func add(_ path: String, _ data: Data) { files.append(StyleExportFile(path: path, data: data)) }
        mutating func add(_ path: String, _ text: String) { files.append(StyleExportFile(path, text)) }

        mutating func note(_ code: String, _ subject: String, _ detail: String) {
            findings.append(StyleDiagnostic(.note, code, subject: subject, detail))
        }

        mutating func warn(_ code: String, _ subject: String, _ detail: String) {
            findings.append(StyleDiagnostic(.warning, code, subject: subject, detail))
        }

        mutating func report(_ target: ThemeTarget, _ diagnostics: [ThemeDiagnostic], drawsTiles: Bool = false) {
            findings += compiled.lossDiagnostics(target)
            for item in diagnostics { warn(item.issue.rawValue, item.role.rawValue, item.detail) }
            guard !drawsTiles else { return }
            for use in compiled.tiles {
                warn("tile-not-drawn", use.role.rawValue, "the pattern “\(use.pattern.key)” becomes a plain color")
            }
        }

        mutating func report(_ losses: [PageTargetLoss], _ diagnostics: [ThemeDiagnostic]) {
            for loss in losses { warn("page-style", loss.part, loss.reason) }
            for item in diagnostics { warn(item.issue.rawValue, item.role.rawValue, item.detail) }
        }

        // MARK: Style sheets and modules

        mutating func css() throws {
            // The studios' own sheet adds the font faces and tiles that only a project knows.
            let isProject = !compiled.tiles.isEmpty || !compiled.boundFaces.isEmpty
            func sheet(_ mode: ThemeMode) throws -> String {
                try isProject ? compiled.css(mode: mode, scope: options.scope).source
                    : CSSThemeProjector.stylesheet(for: theme, mode: mode, scope: options.scope)
            }
            // One rule per line, and both modes set the same properties: the dark part needs only what differs.
            let light = try sheet(.light).split(separator: "\n")
            let same = Set(light)
            let dark = try sheet(.dark).split(separator: "\n").filter { !same.contains($0) && !$0.hasPrefix("/*") }
            report(.css, theme.diagnostics, drawsTiles: true)
            if isProject { findings += compiled.tileDiagnostics(target: "css") }
            for face in compiled.boundFaces {
                note("font-file-needed", face.binding.familyName, "put \(face.binding.file.split(separator: "/").last ?? "") in a folder “fonts”")
            }
            let text = (light + ["@media (prefers-color-scheme: dark) {"] + dark.map { "  " + $0 } + ["}"])
                .joined(separator: "\n") + "\n"
            guard let page = options.pageStyle else {
                add("theme.css", text)
                return
            }
            add("theme.css", text)
            let sheet = try CSSPageProjector.stylesheet(
                for: page, theme: theme, options: .init(info: options.info, scope: options.scope))
            report(sheet.losses, sheet.diagnostics)
            note("page-markup", "page.css", "needs a formatter with CSS Paged Media and sections with the classes page-text or page-chapter")
            add("page.css", sheet.source)
        }

        mutating func typst() throws {
            let isProject = !compiled.tiles.isEmpty
            var template = "// Start a document here. The other files are replaced by the next export.\n"
            if isProject {
                let output = try compiled.typst(availableFamilies: Set(compiled.theme.fontFamilies))
                add("theme.typ", output.theme.source)
                add("style.typ", output.style.source)
                findings += (output.theme.diagnostics + output.style.diagnostics)
                template += "#import \"style.typ\": document-style\n#show: document-style"
                    + (options.mode == .dark ? ".with(mode: \"dark\")\n" : "\n")
            } else {
                let module = TypstThemeProjector.module(for: theme)
                add("theme.typ", module.source)
                report(.typst, module.diagnostics)
                template += TypstThemeProjector.importLines(mode: options.mode)
            }
            if let page = options.pageStyle {
                let module = try TypstPageProjector.module(for: page, theme: theme)
                add("page.typ", module.source)
                report([], module.diagnostics)
                template += TypstPageProjector.importLines(info: options.info, mode: options.mode)
            }
            add("template.typ", template + "\n= Heading\n\nText.\n")
        }

        mutating func latex() throws {
            let package = LaTeXThemeProjector.package(for: theme)
            add("theme.sty", package.source)
            report(.latex, package.diagnostics)
            var template = "% Start a document here. The other files are replaced by the next export.\n"
                + "% Needs LuaLaTeX.\n\\documentclass{article}\n" + LaTeXThemeProjector.importLines(mode: options.mode)
            if let page = options.pageStyle {
                let package = try LaTeXPageProjector.package(for: page, theme: theme)
                add("page.sty", package.source)
                report(package.losses, package.diagnostics)
                template += LaTeXPageProjector.importLines(info: options.info, mode: options.mode)
            }
            add("template.tex", template + "\\begin{document}\n\n\\section{Heading}\n\nText.\n\n\\end{document}\n")
        }

        mutating func designTokens() throws {
            var tokens = style.sources.resolver
            try tokens.set(["name"], to: .string(style.name))
            add("theme.tokens.json", try StyleProjectSources.encoded(tokens))
            note("tokens-only", "styles", "design tokens hold the values, not which part of a document uses them")
        }

        // MARK: Word

        static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

        mutating func word() throws {
            let parts = DOCXThemeProjector.parts(for: theme, mode: options.mode)
            let page = try options.pageStyle.map {
                try DOCXPageProjector.parts(for: $0, theme: theme, info: options.info, mode: options.mode)
            }
            report(.docx, parts.diagnostics)
            if let page { report(page.losses, page.diagnostics) }

            let namespaces = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" "
                + "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
            let package = "http://schemas.openxmlformats.org/package/2006"
            let relations = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
            let type = "application/vnd.openxmlformats-officedocument.wordprocessingml"
            let pageFiles = page?.files ?? []

            let named = [("styles", "styles.xml"), ("settings", "settings.xml"), ("numbering", "numbering.xml")]
                + pageFiles.map { ($0.kind.rawValue, $0.name) }
            add("[Content_Types].xml", Self.header + "<Types xmlns=\"\(package)/content-types\">"
                + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
                + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
                + "<Override PartName=\"/word/document.xml\" ContentType=\"\(type).template.main+xml\"/>"
                + named.map { "<Override PartName=\"/word/\($0.1)\" ContentType=\"\(type).\($0.0)+xml\"/>" }.joined() + "</Types>")
            add("_rels/.rels", Self.header + "<Relationships xmlns=\"\(package)/relationships\">"
                + "<Relationship Id=\"rId1\" Type=\"\(relations)/officeDocument\" Target=\"word/document.xml\"/></Relationships>")
            add("word/_rels/document.xml.rels", Self.header + "<Relationships xmlns=\"\(package)/relationships\">"
                + named.prefix(3).map {
                    "<Relationship Id=\"rIdTemplate-\($0.0)\" Type=\"\(relations)/\($0.0)\" Target=\"\($0.1)\"/>"
                }.joined()
                + pageFiles.map {
                    "<Relationship Id=\"\($0.relationshipID)\" Type=\"\(relations)/\($0.kind.rawValue)\" Target=\"\($0.name)\"/>"
                }.joined() + "</Relationships>")
            add("word/document.xml", Self.header + "<w:document \(namespaces)>\(page?.background ?? parts.background)<w:body><w:p/>"
                + (page?.sectionProperties(.text, isFirst: true) ?? "<w:sectPr/>") + "</w:body></w:document>")
            add("word/styles.xml", wordStyles(parts, startsPages: page?.chaptersAreSections == true))
            add("word/settings.xml", Self.header + "<w:settings \(namespaces)>\(page?.settings ?? parts.settings)</w:settings>")
            add("word/numbering.xml", Self.header + "<w:numbering \(namespaces)>" + wordLists(parts) + "</w:numbering>")
            for file in pageFiles { add("word/\(file.name)", file.xml) }

            if page?.chaptersAreSections == true {
                warn("chapter-pages", "heading.1",
                     "a chapter starts a new page, but not one of its own kind: Word can't do that from a style")
            }
        }

        /// The styles of the theme, completed for typing: what comes after a heading, and styles with lists.
        func wordStyles(_ parts: DOCXThemeParts, startsPages: Bool) -> String {
            var lines = parts.styles.components(separatedBy: "\n")
            for index in lines.indices {
                guard let id = Self.styleID(lines[index], attribute: "w:styleId") else { continue }
                if Self.followedByText.contains(id) {
                    lines[index] = lines[index].replacingOccurrences(of: "/><w:qFormat/>", with: "/><w:next w:val=\"Normal\"/><w:qFormat/>")
                }
                if id == "Heading1", startsPages {
                    lines[index] = lines[index].replacingOccurrences(of: "<w:keepNext/>", with: "<w:keepNext/><w:pageBreakBefore/>")
                }
            }
            let lists = [("ListBullet", "List Bullet", 1), ("ListNumber", "List Number", 2)].map { id, name, number in
                "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/><w:basedOn w:val=\"ListItem\"/><w:qFormat/>"
                    + "<w:pPr><w:numPr><w:numId w:val=\"\(number)\"/></w:numPr></w:pPr></w:style>\n"
            }.joined()
            return lines.joined(separator: "\n").replacingOccurrences(of: "</w:styles>", with: lists + "</w:styles>")
        }

        func wordLists(_ parts: DOCXThemeParts) -> String {
            func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }
            let lists = [
                (parts.unorderedList, parts.layout.unorderedList, "ListBullet"), (parts.orderedList, parts.layout.orderedList, "ListNumber"),
            ]
            let levels = lists.enumerated().map { index, item in
                let (list, layout, style) = item
                return "<w:abstractNum w:abstractNumId=\"\(index)\"><w:multiLevelType w:val=\"multilevel\"/>"
                    + (0..<9).map { level in
                        let text = list.text == "%1" ? "%\(level + 1)." : list.text
                        return "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(list.format)\"/>"
                            + (level == 0 ? "<w:pStyle w:val=\"\(style)\"/>" : "") + "<w:suff w:val=\"\(list.suffix)\"/>"
                            + "<w:lvlText w:val=\"\(text)\"/><w:lvlJc w:val=\"\(list.justification)\"/><w:pPr>"
                            + "<w:ind w:left=\"\(twips(layout.indent * Double(level + 1)))\" w:hanging=\"\(twips(layout.hanging))\"/></w:pPr>"
                            + list.runProperties + "</w:lvl>"
                    }.joined() + "</w:abstractNum>"
            }.joined()
            return levels + (1...2).map { "<w:num w:numId=\"\($0)\"><w:abstractNumId w:val=\"\($0 - 1)\"/></w:num>" }.joined()
        }

        /// The paragraph styles after which plain text follows.
        static let followedByText: Set<String> = Set((1...6).map { "Heading\($0)" } + ["Title", "Subtitle", "Byline", "TOCHeading", "Caption"])

        static func styleID(_ line: String, attribute: String) -> String? {
            guard let start = line.range(of: "\(attribute)=\""), let end = line[start.upperBound...].firstIndex(of: "\"") else { return nil }
            return String(line[start.upperBound..<end])
        }

        // MARK: OpenDocument

        /// LibreOffice's own names, so that its menus, shortcuts and table of contents use the styles.
        static let libreOfficeNames: [String: String] = {
            var names = [
                "Quote": "Quotations", "Caption": "Caption", "FootnoteText": "Footnote", "TOCHeading": "Contents Heading",
                "Strong": "Strong Emphasis", "Hyperlink": "Internet link", "Code": "Preformatted Text", "InlineCode": "Source Text",
                "FootnoteReference": "Footnote anchor",
            ]
            for level in 1...6 {
                names["Heading\(level)"] = "Heading \(level)"
                names["TOC\(level)"] = "Contents \(level)"
            }
            return names
        }()

        mutating func openDocument() throws {
            let parts = ODTThemeProjector.parts(for: theme, mode: options.mode)
            let page = try options.pageStyle.map {
                try ODTPageProjector.parts(for: $0, theme: theme, info: options.info, mode: options.mode)
            }
            report(.odt, parts.diagnostics)
            if let page { report(page.losses, page.diagnostics) }
            warn("table-styles", "table", "a template can't hold the look of tables; LibreOffice uses its own")

            let namespaces = [
                ("office", "office"), ("style", "style"), ("text", "text"), ("table", "table"), ("draw", "drawing"),
                ("fo", "xsl-fo-compatible"), ("svg", "svg-compatible"), ("config", "config"),
            ].map { "xmlns:\($0.0)=\"urn:oasis:names:tc:opendocument:xmlns:\($0.1):1.0\"" }.joined(separator: " ")
                + " xmlns:xlink=\"http://www.w3.org/1999/xlink\" office:version=\"1.3\""
            let type = "application/vnd.oasis.opendocument.text-template"

            // Text without a page of its own stands on the master page `Standard`, so the plain pages get this name.
            func standard(_ xml: String) -> String { xml.replacingOccurrences(of: "\"PageStyleText\"", with: "\"Standard\"") }
            let layouts = page.map { standard($0.automaticStyles) }
                ?? "<style:page-layout style:name=\"PageLayout\"><style:page-layout-properties fo:page-width=\"595.276pt\" fo:page-height=\"841.89pt\" fo:margin=\"56.693pt\" \(parts.pageProperties)/></style:page-layout>"
            let masters = page.map { standard($0.masterStyles) }
                ?? "<style:master-page style:name=\"Standard\" style:page-layout-name=\"PageLayout\"/>"
            let first = page?.firstPageNumber.map {
                "<style:style style:name=\"First\" style:family=\"paragraph\" style:parent-style-name=\"Standard\" style:master-page-name=\"Standard\">"
                    + "<style:paragraph-properties style:page-number=\"\($0)\"/></style:style>"
            }

            add("mimetype", type)
            add("content.xml", Self.header + "<office:document-content \(namespaces)><office:automatic-styles>\(first ?? "")</office:automatic-styles>"
                + "<office:body><office:text><text:p text:style-name=\"\(first == nil ? "Standard" : "First")\"/></office:text></office:body>"
                + "</office:document-content>")
            add("styles.xml", Self.header + "<office:document-styles \(namespaces)><office:styles>"
                + openDocumentStyles(parts, chapterMaster: page?.chapterMaster) + "</office:styles><office:automatic-styles>\(layouts)</office:automatic-styles>"
                + "<office:master-styles>\(masters)</office:master-styles></office:document-styles>")
            add("settings.xml", Self.header + "<office:document-settings \(namespaces)><office:settings>"
                + "<config:config-item-set config:name=\"ooo:configuration-settings\">\(parts.settings)</config:config-item-set>"
                + "</office:settings></office:document-settings>")
            let pictures = page?.pictures ?? []
            for picture in pictures { add(picture.path, picture.data) }
            func entry(_ path: String, _ type: String) -> String {
                "<manifest:file-entry manifest:full-path=\"\(path)\" manifest:media-type=\"\(type)\"/>"
            }
            add("META-INF/manifest.xml", Self.header
                + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.3\">"
                + entry("/", type) + ["content.xml", "styles.xml", "settings.xml"].map { entry($0, "text/xml") }.joined()
                + pictures.map { entry($0.path, $0.mediaType) }.joined() + "</manifest:manifest>")
        }

        func openDocumentStyles(_ parts: ODTThemeParts, chapterMaster: String?) -> String {
            var lines = parts.styles.components(separatedBy: "\n")
            var body = ""
            for index in lines.indices where lines[index].hasPrefix("<style:style ") {
                guard let id = Self.styleID(lines[index], attribute: "style:name"),
                      let old = Self.styleID(lines[index], attribute: "style:display-name") else { continue }
                if id == "Normal" {
                    lines[index] = lines[index].replacingOccurrences(
                        of: "style:name=\"Normal\" style:display-name=\"Normal\"", with: "style:name=\"Standard\"")
                    // What follows a heading by default. It has spaces of its own unless it is set.
                    body = lines[index].replacingOccurrences(
                        of: "style:name=\"Standard\"",
                        with: "style:name=\"Text_20_body\" style:display-name=\"Text body\" style:parent-style-name=\"Standard\"")
                    continue
                }
                if let name = Self.libreOfficeNames[id] {
                    lines[index] = lines[index].replacingOccurrences(
                        of: "style:display-name=\"\(old)\"", with: "style:display-name=\"\(name)\"")
                }
                if Self.followedByText.contains(id) {
                    lines[index] = lines[index].replacingOccurrences(
                        of: "style:family=\"paragraph\"", with: "style:family=\"paragraph\" style:next-style-name=\"Text_20_body\"")
                }
                if id == "Heading1", let chapterMaster {
                    lines[index] = lines[index].replacingOccurrences(
                        of: "style:family=\"paragraph\"", with: "style:family=\"paragraph\" style:master-page-name=\"\(chapterMaster)\"")
                }
            }
            let lists = [("ListBullet", "List 1", "Bullet"), ("ListNumber", "Numbering 1", "NumberDot")].map { id, name, list in
                "<style:style style:name=\"\(id)\" style:display-name=\"\(name)\" style:family=\"paragraph\" style:parent-style-name=\"ListItem\" style:list-style-name=\"\(list)\"/>\n"
            }.joined()
            return lines.joined(separator: "\n") + body + lists
        }
    }
}
