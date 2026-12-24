// SPDX-License-Identifier: Apache-2.0
// Writes every case for every target: typst/, latex/, weasyprint/, chromium/, docx/ and odt/, each with one folder
// per case. The folders of docx/ and odt/ hold the unpacked document.
import DocumentStyles
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("usage: page-style <out-dir>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let theme = try ResolvedTheme(BuiltinThemes.all[0])
// Fonts that every Typst brings, so the pages are the same on every machine.
let fonts: Set<String> = ["Libertinus Serif", "DejaVu Sans Mono"]

/// The sample text. It has no character that a target would read as markup.
enum Block {
    case heading(Int, String)
    case paragraphs(Int)
    case line(String)
    case pageBreak
}

let sentence = "A page style says where the text stands and what is around it. It belongs to the document. "
let sample = String(repeating: sentence, count: 4)

func write(_ name: String, _ style: PageStyle, cover: String? = nil, info: PageDocumentInfo, blocks: [Block]) throws {
    // The stored form is what gets rendered.
    guard try PageStyle.decode(style.jsonData()) == style.validated() else { fatalError("\(name) changed in JSON") }
    func save(_ target: String, _ files: [String: String]) throws {
        let folder = out.appendingPathComponent("\(target)/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, text) in files {
            let url = folder.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }
    func text(_ block: (Block) -> String) -> String { blocks.map(block).joined() }

    let typst = text {
        switch $0 {
        case .heading(let level, let title): String(repeating: "=", count: level) + " \(title)\n\n"
        case .paragraphs(let count): String(repeating: sample + "\n\n", count: count)
        case .line(let words): words + "\n\n"
        case .pageBreak: "#pagebreak()\n"
        }
    }
    try save(
        "typst",
        [
            "theme.typ": TypstThemeProjector.module(for: theme, options: .init(availableFamilies: fonts)).source,
            "page.typ": try TypstPageProjector.module(
                for: style, theme: theme, options: .init(availableFamilies: fonts, path: "page.typ")
            ).source,
            "main.typ": TypstThemeProjector.importLines() + TypstPageProjector.importLines(info: info)
                + (cover.map { "#page-cover[= \($0)]\n" } ?? "") + typst,
        ])

    let latex = text {
        switch $0 {
        case .heading(let level, let title): "\\\(["section", "subsection"][level - 1])*{\(title)}\n\n"
        case .paragraphs(let count): String(repeating: sample + "\n\n", count: count)
        case .line(let words): words + "\n\n"
        case .pageBreak: "\\clearpage\n"
        }
    }
    let package = try LaTeXPageProjector.package(for: style, theme: theme)
    try save(
        "latex",
        [
            "page.sty": package.source,
            "main.tex": "\\documentclass[11pt]{article}\n" + LaTeXPageProjector.importLines(info: info)
                + "\\setlength\\parindent{0pt}\\setlength\\parskip{6pt}\\sloppy\n\\begin{document}\n"
                + (cover.map { "\\begin{pagestylecover}\n\\section{\($0)}\n\\end{pagestylecover}\n" } ?? "")
                + latex + "\\end{document}\n",
        ])

    // A section for the cover, for each chapter and for the text before them.
    var html = cover.map { "<section class=\"page-cover\"><h1>\($0)</h1></section>\n" } ?? ""
    var chapters: [String] = []
    var open = false
    for block in blocks {
        if case .heading(info.chapterLevel, let title) = block, style.chapterStart != .running {
            chapters.append(title)
            html += (open ? "</section>\n" : "") + "<section class=\"page-chapter page-chapter-\(chapters.count)\">\n"
            open = true
        } else if !open {
            html += "<section class=\"page-text\">\n"
            open = true
        }
        switch block {
        case .heading(let level, let title): html += "<h\(level)>\(title)</h\(level)>\n"
        case .paragraphs(let count): html += String(repeating: "<p>\(sample)</p>\n", count: count)
        case .line(let words): html += "<p>\(words)</p>\n"
        case .pageBreak: html += "<div style=\"break-after: page\"></div>\n"
        }
    }
    html += "</section>\n"
    for (target, renderer) in [("weasyprint", CSSPageRenderer.pagedMedia), ("chromium", .chromium)] {
        let sheet = try CSSPageProjector.stylesheet(
            for: style, theme: theme, options: .init(renderer: renderer, info: info, chapters: chapters))
        let head = "<!doctype html>\n<html lang=\"en\"><meta charset=\"utf-8\"><title>\(name)</title>\n"
        let styles = [CSSThemeProjector.stylesheet(for: theme, mode: .light), sheet.source]
            .map { "<style>\n\($0)</style>\n" }.joined()
        try save(
            target,
            [
                "main.html": head + styles + "<body><main>\n\(html)</main></body></html>\n",
                "losses.txt": sheet.losses.map { "\($0.part): \($0.reason)\n" }.joined(),
            ])
    }
    try save("docx", docx(style, cover: cover, info: info, blocks: blocks))
    try save("odt", odt(style, cover: cover, info: info, blocks: blocks))
}

let book = PageDocumentInfo(title: "Handbook “A\\B” #1", author: "A. Author")
// The second chapter has one page, so an empty verso page follows in every target.
let chapters: [Block] = [
    .heading(1, "Basics"), .paragraphs(14), .pageBreak, .line("Last page."), .heading(1, "Interlude"), .paragraphs(1),
    .heading(1, "Usage"), .heading(2, "Setup"), .paragraphs(14),
]
try write("book", BuiltinPageStyles.book, cover: "Handbook", info: book, blocks: chapters)

var draft = BuiltinPageStyles.book
draft.name = "Draft"
draft.binding = .right
draft.background = .code
draft.watermark = PageWatermark(text: "DRAFT")
draft.columns = PageColumns(count: 2, gap: .mm(6))
// An even number on the first page, which is recto all the same.
draft.numbering = PageNumbering(style: .lowerRoman, start: 4)
draft.opener.watermark = .remove
draft.header = PageRunningText(PageBand(inside: [.author], outside: [.sectionTitle]))
draft.footer = PageRunningText(PageBand(center: [.pageNumber, .text(" of "), .pageCount]))
draft.opener.footer = .inherit
try write("draft", draft, info: book, blocks: chapters)

let plain: [Block] = [.heading(1, "Title"), .paragraphs(14), .heading(2, "Part"), .paragraphs(14)]
try write("a4", BuiltinPageStyles.a4Report, info: .init(), blocks: plain)
var landscape = BuiltinPageStyles.letterReport
landscape.orientation = .landscape
landscape.columns = PageColumns(count: 3, gap: .inch(0.25))
landscape.header = PageRunningText(PageBand(inside: [.documentTitle], outside: [.chapterTitle]))
try write("letter", landscape, info: .init(title: "Report", chapterLevel: 2), blocks: plain)
