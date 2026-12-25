// SPDX-License-Identifier: Apache-2.0
// Every format gives complete files, and says what it can't show. Scripts/check-templates.sh opens the
// templates in LibreOffice.
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing
import ZIPFormat
#if canImport(FoundationXML)
import FoundationXML
#endif

private func files(_ export: StyleExport) -> [String: String] {
    Dictionary(uniqueKeysWithValues: export.files.map { ($0.path, String(decoding: $0.data, as: UTF8.self)) })
}

private func style(_ theme: Int = 0) throws -> StyleDocument { try StyleDocument(theme: BuiltinThemes.all[theme]) }

private func isWellFormed(_ xml: String) -> Bool { XMLParser(data: Data(xml.utf8)).parse() }

@Test func everyFormatExportsEveryBuiltInTheme() throws {
    for index in BuiltinThemes.all.indices {
        let style = try style(index)
        for format in StyleExportFormat.allCases {
            for page in [nil, BuiltinPageStyles.book] {
                let export = try StyleExporter.export(style, as: format, options: .init(mode: .dark, pageStyle: page))
                #expect(!export.files.isEmpty)
                #expect(Set(export.files.map(\.path)).count == export.files.count)
                #expect(export.findings.allSatisfy { $0.target == format.rawValue && $0.severity != .error })
                #expect(try (export.fileData() == nil) == export.isFolder)
                for (path, text) in files(export) where path.hasSuffix(".xml") || path.hasSuffix(".rels") {
                    #expect(isWellFormed(text), "\(style.name) \(path)")
                }
            }
        }
    }
}

@Test func aWordTemplateIsCompleteAndReadyForTyping() throws {
    let export = try StyleExporter.export(style(), as: .word, options: .init(pageStyle: BuiltinPageStyles.book))
    #expect(export.fileName == "\(BuiltinThemes.all[0].name).dotx")
    #expect(export.files.first?.path == "[Content_Types].xml")
    let parts = files(export)
    let types = try #require(parts["[Content_Types].xml"])
    #expect(types.contains("wordprocessingml.template.main+xml"))
    // Every part has a type, and every relationship leads to a part.
    for path in parts.keys where path.hasPrefix("word/") && !path.hasSuffix(".rels") {
        #expect(types.contains("PartName=\"/\(path)\""), "\(path)")
    }
    let relations = try #require(parts["word/_rels/document.xml.rels"])
    for target in relations.components(separatedBy: "Target=\"").dropFirst().map({ $0.prefix { $0 != "\"" } }) {
        #expect(parts["word/\(target)"] != nil, "\(target)")
    }
    let styles = try #require(parts["word/styles.xml"])
    #expect(styles.contains("<w:name w:val=\"heading 1\"/><w:next w:val=\"Normal\"/>"))
    #expect(styles.contains("<w:pageBreakBefore/>"))
    #expect(styles.contains("w:styleId=\"ListBullet\"") && styles.contains("w:styleId=\"ListNumber\""))
    #expect(export.findings.contains { $0.code == "chapter-pages" })
}

@Test func anOpenDocumentTemplateUsesTheNamesOfLibreOffice() throws {
    let export = try StyleExporter.export(style(), as: .openDocument, options: .init(pageStyle: BuiltinPageStyles.a4Report))
    #expect(export.files.first == StyleExportFile(
        path: "mimetype", data: Data("application/vnd.oasis.opendocument.text-template".utf8)))
    let styles = try #require(files(export)["styles.xml"])
    for name in ["Heading 1", "Quotations", "Strong Emphasis", "Text body", "List 1", "Numbering 1"] {
        #expect(styles.contains("style:display-name=\"\(name)\""), "\(name)")
    }
    #expect(styles.contains("<style:style style:name=\"Standard\""))
    #expect(styles.contains("<style:master-page style:name=\"Standard\""))
    #expect(!styles.contains("\"PageStyleText\""))
    #expect(!styles.contains("\"Normal\""))
    let manifest = try #require(files(export)["META-INF/manifest.xml"])
    for file in export.files where !["mimetype", "META-INF/manifest.xml"].contains(file.path) {
        #expect(manifest.contains("full-path=\"\(file.path)\""), "\(file.path)")
    }
}

@Test func templatesAreArchivesWithTheListedFiles() throws {
    for format in [StyleExportFormat.word, .openDocument] {
        let export = try StyleExporter.export(style(), as: format, options: .init(pageStyle: BuiltinPageStyles.a4Report))
        let data = try #require(try export.fileData())
        #expect(try data == export.fileData())
        let archive = try ZIPReader(data: data)
        #expect(archive.entries.map(\.path) == export.files.map(\.path))
        for (entry, file) in zip(archive.entries, export.files) { #expect(try archive.data(for: entry) == file.data) }
    }
    // Programs recognize an OpenDocument template by its type at byte 38, uncompressed and without extra fields.
    let data = try #require(try StyleExporter.export(style(), as: .openDocument).fileData())
    #expect(data.dropFirst(30).starts(with: Data("mimetypeapplication/vnd.oasis.opendocument.text-template".utf8)))
}

@Test func theStyleSheetHasBothModes() throws {
    let style = try style()
    let export = try StyleExporter.export(style, as: .css)
    #expect(export.fileName == "\(style.name).css")
    let css = try String(decoding: #require(try export.fileData()), as: UTF8.self)
    let parts = css.components(separatedBy: "@media (prefers-color-scheme: dark) {\n")
    #expect(parts.count == 2)
    let theme = try style.theme()
    #expect(parts[0].contains(theme.color("color/ink", mode: .light)!))
    #expect(!parts[0].contains(theme.color("color/ink", mode: .dark)!))
    #expect(parts[1].contains(theme.color("color/ink", mode: .dark)!))
    #expect(css.filter { $0 == "{" }.count == css.filter { $0 == "}" }.count)
    // Every rule stands on a line of its own, so leaving out equal lines leaves out whole rules.
    for line in parts[1].split(separator: "\n").dropLast() {
        #expect(line.filter { $0 == "{" }.count == line.filter { $0 == "}" }.count, "\(line)")
    }
}

@Test func modulesComeWithAStartingDocument() throws {
    let options = StyleExportOptions(mode: .dark, pageStyle: BuiltinPageStyles.a4Report, info: .init(title: "Plan"))
    let typst = try StyleExporter.export(style(), as: .typst, options: options)
    #expect(typst.isFolder)
    #expect(Set(files(typst).keys) == ["theme.typ", "page.typ", "template.typ"])
    #expect(files(typst)["template.typ"]!.contains("title: \"Plan\""))
    let latex = try StyleExporter.export(style(), as: .latex, options: options)
    #expect(Set(files(latex).keys) == ["theme.sty", "page.sty", "template.tex"])
    #expect(files(latex)["template.tex"]!.contains("\\docthemesetup{mode=dark}"))
}

@Test func theExportNamesWhatIsMissing() throws {
    // Petrol draws a tile and binds font files.
    let petrol = StyleDocument(name: "Petrol", sources: try Petrol.sources())
    let word = try StyleExporter.export(petrol, as: .word)
    #expect(word.findings.contains { $0.code == "tile-not-drawn" })
    #expect(word.findings.contains { $0.code == "fonts-not-included" && $0.subject.contains("Source Sans 3") })
    #expect(try StyleExporter.export(petrol, as: .css).findings.contains { $0.code == "font-file-needed" })
    #expect(try Set(files(StyleExporter.export(petrol, as: .typst)).keys) == ["theme.typ", "style.typ", "template.typ"])
    let page = try StyleExporter.export(petrol, as: .word, options: .init(pageStyle: BuiltinPageStyles.book))
    #expect(page.findings.contains { $0.code == "page-text-missing" })
}

@Test func theTokensAndTheStyleOpenAgain() throws {
    let style = try style()
    let tokens = try StyleExporter.export(style, as: .designTokens)
    #expect(tokens.fileName == "\(style.name).tokens.json")
    let resolver = try DTCGResolver(data: tokens.files[0].data)
    #expect(try resolver.resolveStrict(context: ["mode": "dark"], pxPerRem: 16).color("color.ink") != nil)
    let copy = try StyleExporter.export(style, as: .styleDocument)
    #expect(try StyleDocument.open(copy.files[0].data) == style.validated())
}
