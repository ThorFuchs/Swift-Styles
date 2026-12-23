// SPDX-License-Identifier: Apache-2.0
// Writes one folder per case with theme.typ, page.typ and main.typ.
import DocumentStyles
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("usage: page-style <out-dir>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let theme = try ResolvedTheme(BuiltinThemes.all[0])
// Fonts that every Typst brings, so the pages are the same on every machine.
let fonts: Set<String> = ["Libertinus Serif", "DejaVu Sans Mono"]

let paragraph = "A page style says where the text stands and what is around it. It belongs to the document. "
let filler = String(repeating: String(repeating: paragraph, count: 4) + "\n\n", count: 14)

func write(_ name: String, _ style: PageStyle, cover: Bool = false, info: PageDocumentInfo, body: String) throws {
    let folder = out.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let themeModule = TypstThemeProjector.module(for: theme, options: .init(availableFamilies: fonts))
    let pageModule = try TypstPageProjector.module(
        for: style, theme: theme, options: .init(availableFamilies: fonts, path: "page.typ"))
    let main =
        TypstThemeProjector.importLines() + TypstPageProjector.importLines(info: info)
        + (cover ? "#page-cover[= Handbook]\n" : "") + body
    // The stored form is what gets rendered.
    guard try PageStyle.decode(style.jsonData()) == style.validated() else { fatalError("\(name) changed in JSON") }
    for (file, text) in [("theme.typ", themeModule.source), ("page.typ", pageModule.source), ("main.typ", main)] {
        try Data(text.utf8).write(to: folder.appendingPathComponent(file))
    }
}

let book = PageDocumentInfo(title: "Handbook “A\\B” #1", author: "A. Author")
// The first chapter ends on a recto page, so an empty verso page follows.
let chapters =
    "= Basics\n\n" + filler + "#pagebreak()\nLast page.\n\n= Usage\n\n== Setup\n\n" + filler
try write("book", BuiltinPageStyles.book, cover: true, info: book, body: chapters)

var draft = BuiltinPageStyles.book
draft.name = "Draft"
draft.binding = .right
draft.background = .code
draft.watermark = PageWatermark(text: "DRAFT")
draft.columns = PageColumns(count: 2, gap: .mm(6))
draft.numbering = PageNumbering(style: .lowerRoman, start: 5)
draft.opener.watermark = .remove
draft.header = PageRunningText(PageBand(inside: [.author], outside: [.sectionTitle]))
draft.footer = PageRunningText(PageBand(center: [.pageNumber, .text(" of "), .pageCount]))
draft.opener.footer = .inherit
try write("draft", draft, info: book, body: chapters)

let plain = "= Title\n\n" + filler + "== Part\n\n" + filler
try write("a4", BuiltinPageStyles.a4Report, info: .init(), body: plain)
var landscape = BuiltinPageStyles.letterReport
landscape.orientation = .landscape
landscape.header = PageRunningText(PageBand(inside: [.documentTitle], outside: [.chapterTitle]))
try write("letter", landscape, info: .init(title: "Report", chapterLevel: 2), body: plain)
