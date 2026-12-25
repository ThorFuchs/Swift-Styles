import Foundation
import Testing

@testable import DocumentStyles

@Suite("Page styles in LaTeX")
struct LaTeXPageProjectorTests {
    let theme = try! ResolvedTheme(BuiltinThemes.all[0])

    @Test func packageWritesGeometryAndOnlyWhatIsUsed() throws {
        let book = try LaTeXPageProjector.package(for: BuiltinPageStyles.book, theme: theme).source
        #expect(book.contains("paperwidth=170mm, paperheight=240mm"))
        #expect(book.contains("inner=20mm, outer=28mm"))
        #expect(book.contains("\\newcommand\\pagestyle@chapter{\\pagestyle@open{opener}}"))
        #expect(!book.contains("{pagestyle@header@opener}"))
        #expect(book.contains("{pagestyle@footer@opener}"))
        #expect(!book.contains("multicols"))
        let a4 = try LaTeXPageProjector.package(for: BuiltinPageStyles.a4Report, theme: theme).source
        #expect(a4.contains("left=22mm, right=22mm"))
        #expect(a4.contains("\\newcommand\\pagestyle@chapter{}"))
        var style = BuiltinPageStyles.a4Report
        style.margins.top = .pt(72)
        style.columns.count = 3
        let columns = try LaTeXPageProjector.package(for: style, theme: theme).source
        #expect(columns.contains("top=72bp"))
        #expect(columns.contains("\\begin{multicols*}{3}"))
        style.columns.count = 0
        #expect(throws: PageStyleError.invalidValue("columns.count")) {
            try LaTeXPageProjector.package(for: style, theme: theme)
        }
    }

    @Test func outsideFollowsTheSide() throws {
        var style = BuiltinPageStyles.book
        style.header = PageRunningText(PageBand(inside: [.text("in")], outside: [.text("out")]))
        let left = try LaTeXPageProjector.package(for: style, theme: theme).source
        #expect(
            left.contains("\\ifpagestyle@verso\\pagestyle@band{out}{}{in}\\else\\pagestyle@band{in}{}{out}\\fi"))
        style.binding = .right
        let right = try LaTeXPageProjector.package(for: style, theme: theme).source
        #expect(right.contains("outer=20mm, inner=28mm"))
        #expect(
            right.contains("\\ifpagestyle@verso\\pagestyle@band{in}{}{out}\\else\\pagestyle@band{out}{}{in}\\fi"))
    }

    @Test func sectionsSwitchTheLayout() throws {
        var style = BuiltinPageStyles.book
        let plain = try LaTeXPageProjector.package(for: style, theme: theme).source
        #expect(plain.contains("\\pagestyle@layout{240mm}{170mm}"))
        #expect(!plain.contains("TrimBox ["))
        style.bleed = .pt(10)
        style.index.columns = PageColumns(count: 3, gap: .mm(5))
        let print = try LaTeXPageProjector.package(for: style, theme: theme).source
        #expect(print.contains("/TrimBox [10 10 "))
        #expect(print.contains("\\begin{multicols*}{3}"))
        #expect(print.contains("\\RequirePackage{multicol}"))
    }

    @Test func wordsCannotBecomeCommands() throws {
        #expect(
            LaTeXPageProjector.escaped("\\x{1}$&#_%^~\n")
                == "\\textbackslash{}x\\{1\\}\\$\\&\\#\\_\\%\\textasciicircum{}\\textasciitilde{} ")
        #expect(LaTeXPageProjector.escaped("a--b") == "a-\\kern0pt{}-\\kern0pt{}b")
        var style = BuiltinPageStyles.a4Report
        style.name = "x\n\\input{y}"
        #expect(try !LaTeXPageProjector.package(for: style, theme: theme).source.contains("\n\\input"))
        let lines = LaTeXPageProjector.importLines(
            info: .init(title: "50 % {A}", chapterLevel: 2), mode: .dark, firstHeading: .chapter)
        #expect(lines == "\\usepackage{page}\n\\pagestylesetup{mode=dark, title={50 \\% \\{A\\}}}\n")
        #expect(
            LaTeXPageProjector.importLines(firstHeading: .chapter)
                == "\\usepackage{page}\n\\pagestylesetup{chapter-level=0}\n")
    }

    @Test func approximatedWeightsAreReported() throws {
        #expect(try LaTeXPageProjector.package(for: BuiltinPageStyles.book, theme: theme).losses.isEmpty)
        var custom = BuiltinThemes.all[0].customizedCopy()
        try custom.updateStyle(.pageHeader) { $0.text = .init(weight: .semibold) }
        let losses = try LaTeXPageProjector.package(for: BuiltinPageStyles.book, theme: ResolvedTheme(custom)).losses
        #expect(losses.map(\.part) == ["page.header"])
    }
}

@Suite("Page styles in CSS")
struct CSSPageProjectorTests {
    let theme = try! ResolvedTheme(BuiltinThemes.all[0])
    let info = PageDocumentInfo(title: "Handbook")

    @Test func pagedMediaCarriesTheBook() throws {
        let sheet = try CSSPageProjector.stylesheet(for: BuiltinPageStyles.book, theme: theme, options: .init(info: info))
        #expect(sheet.losses.isEmpty)
        #expect(sheet.source.contains("size: 170mm 240mm;"))
        #expect(sheet.source.contains("@page :right {\n  margin: 24mm 28mm 30mm 20mm;\n  @top-right { content: string(page-chapter, first);"))
        #expect(sheet.source.contains("@page :left {\n  margin: 24mm 20mm 30mm 28mm;\n  @top-left { content: \"Handbook\";"))
        #expect(sheet.source.contains("@page page-chapter:nth(1 of page-chapter)"))
        #expect(sheet.source.contains("@page :blank"))
        #expect(sheet.source.contains("break-before: right;"))
    }

    @Test func chromiumSaysWhatItDrops() throws {
        var options = CSSPageOptions(renderer: .chromium, info: info, chapters: ["One", "Two"])
        let sheet = try CSSPageProjector.stylesheet(for: BuiltinPageStyles.book, theme: theme, options: options)
        #expect(sheet.losses.map(\.part) == ["opener", "chapterStart"])
        #expect(sheet.source.contains("@page page-chapter-2:right {\n  @top-right { content: \"Two\";"))
        #expect(!sheet.source.contains(":nth("))
        #expect(!sheet.source.contains("string("))
        options.chapters = []
        let without = try CSSPageProjector.stylesheet(for: BuiltinPageStyles.book, theme: theme, options: options)
        #expect(without.losses.map(\.part).contains("header.chapter-title"))

        var style = BuiltinPageStyles.a4Report
        style.watermark = PageWatermark(text: "Draft")
        style.header = PageRunningText(PageBand(center: [.sectionTitle]))
        let marked = try CSSPageProjector.stylesheet(for: style, theme: theme, options: options)
        #expect(marked.losses.map(\.part) == ["header.section-title", "watermark"])
        #expect(marked.source.contains("position: fixed;"))
    }

    @Test func sectionsHavePagesOfTheirOwn() throws {
        var style = BuiltinPageStyles.book
        style.bleed = .mm(3)
        let paged = try CSSPageProjector.stylesheet(for: style, theme: theme, options: .init(info: info))
        #expect(paged.losses.isEmpty)
        #expect(paged.source.contains("bleed: 3mm;"))
        #expect(paged.source.contains("@page page-landscape {\n  size: 240mm 170mm;"))
        #expect(paged.source.contains("@page page-index-chapter:nth(1 of page-index-chapter)"))
        let chromium = try CSSPageProjector.stylesheet(
            for: style, theme: theme, options: .init(renderer: .chromium, info: info, chapters: ["One", "Two"]))
        #expect(chromium.losses.map(\.part).contains("bleed"))
        #expect(!chromium.source.contains("bleed:"))
        #expect(chromium.source.contains("@page page-landscape-2:right {\n  @top-right { content: \"Two\";"))
        #expect(chromium.source.contains(".page-index.page-chapter-1 { page: page-index-1; }"))
    }

    @Test func numbersWithAStartAndMixedPlacesAreReported() throws {
        var style = BuiltinPageStyles.a4Report
        style.numbering.start = 5
        style.footer = PageRunningText(PageBand(center: [.pageNumber, .text(" / "), .pageCount]))
        let sheet = try CSSPageProjector.stylesheet(for: style, theme: theme)
        #expect(sheet.source.contains("counter-set: page 5;"))
        #expect(sheet.losses.map(\.part) == ["footer.page-count"])
        var custom = BuiltinThemes.all[0].customizedCopy()
        try custom.updateStyle(.pageNumber) { $0.text = .init(weight: .bold) }
        style.numbering.start = 1
        let mixed = try CSSPageProjector.stylesheet(for: style, theme: ResolvedTheme(custom))
        #expect(mixed.losses.map(\.part) == ["page.number"])
    }

    @Test func wordsCannotBecomeCSS() throws {
        #expect(CSSPageProjector.quoted("a\"b\\c\n</style>") == "\"a\\22 b\\5c c \\3c /style\\3e \"")
        var style = BuiltinPageStyles.a4Report
        style.name = "x */ </style>"
        style.watermark = PageWatermark(text: "\"'</text>&)")
        for renderer in CSSPageRenderer.allCases {
            let source = try CSSPageProjector.stylesheet(
                for: style, theme: theme, options: .init(renderer: renderer)
            ).source
            #expect(!source.contains("</"))
            #expect(source.components(separatedBy: "*/").count == 2)
        }
    }
}
