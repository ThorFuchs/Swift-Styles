import Foundation
import Testing

@testable import DocumentStyles

@Suite("Page styles")
struct PageStyleTests {
    let theme = try! ResolvedTheme(BuiltinThemes.all[0])

    @Test func builtinsAreValidAndRoundTrip() throws {
        for style in BuiltinPageStyles.all {
            #expect(try style.validated() == style)
            #expect(try PageStyle.decode(style.jsonData()) == style)
            #expect(BuiltinPageStyles.style(named: style.name.uppercased()) == style)
            #expect(BuiltinPageStyles.style(named: style.id.uuidString) == style)
        }
        #expect(BuiltinPageStyles.style(named: "None") == nil)
        #expect(BuiltinPageStyles.style(named: nil) == nil)
    }

    @Test func jsonTellsInheritFromRemove() throws {
        let json = String(decoding: try BuiltinPageStyles.book.jsonData(), as: UTF8.self)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let opener = try #require(object["opener"] as? [String: Any])
        #expect(opener["header"] is NSNull)
        #expect(opener["footer"] is [String: Any])
        #expect(opener["watermark"] == nil)
        let read = try PageStyle.decode(Data(json.utf8))
        #expect(read.opener.header == .remove)
        #expect(read.opener.watermark == .inherit)
    }

    @Test func contentsReadFromJSON() throws {
        let band = PageBand(outside: [.pageNumber, .text(" / "), .pageCount])
        let data = try JSONEncoder().encode(band)
        #expect(try JSONDecoder().decode(PageBand.self, from: data) == band)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PageBand.self, from: Data(##"{"center":["#set page()"]}"##.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PagePaper.self, from: Data(#"{"name":"a4","width":{"value":1,"unit":"mm"}}"#.utf8))
        }
    }

    @Test func marginsMirrorOnVerso() {
        let book = BuiltinPageStyles.book
        let mm = 72 / 25.4
        #expect(abs(book.textArea(page: 1).x - 20 * mm) < 1e-9)
        #expect(abs(book.textArea(page: 2).x - 28 * mm) < 1e-9)
        #expect(book.textArea(page: 1).width == book.textArea(page: 2).width)
        var right = book
        right.binding = .right
        #expect(abs(right.textArea(page: 1).x - 28 * mm) < 1e-9)
        #expect(BuiltinPageStyles.a4Report.textArea(page: 1).x == BuiltinPageStyles.a4Report.textArea(page: 2).x)
        var turned = BuiltinPageStyles.a4Report
        turned.orientation = .landscape
        #expect(turned.pageSize.width == .mm(297))
    }

    @Test func invalidStylesSayWhy() {
        func error(_ change: (inout PageStyle) -> Void) -> PageStyleError? {
            var style = BuiltinPageStyles.book
            change(&style)
            do {
                _ = try style.validated()
                return nil
            } catch { return error as? PageStyleError }
        }
        #expect(error { $0.formatVersion = 3 } == .unsupportedFormat(3))
        #expect(error { $0.name = "  " } == .invalidIdentity)
        #expect(error { $0.margins.inside = .mm(150) } == .noRoomForText)
        #expect(error { $0.margins.top = .mm(-1) } == .invalidValue("margins.top"))
        #expect(error { $0.margins.top = .mm(.nan) } == .invalidValue("margins.top"))
        #expect(error { $0.columns = PageColumns(count: 6, gap: .mm(20)) } == .noRoomForText)
        #expect(error { $0.columns.count = 0 } == .invalidValue("columns.count"))
        #expect(error { $0.sides = .single } == .invalidValue("chapterStart"))
        #expect(
            error {
                $0.sides = .single
                $0.chapterStart = .newPage
            } == .invalidValue("header.verso"))
        #expect(error { $0.numbering = PageNumbering(style: .lowerRoman, start: 0) } == .invalidValue("numbering.start"))
        #expect(error { $0.headerGap = .mm(30) } == .invalidValue("headerGap"))
        #expect(error { $0.watermark = PageWatermark(text: "A\nB") } == .invalidValue("watermark.text"))
        #expect(error { $0.watermark = PageWatermark(text: "A", opacity: 2) } == .invalidValue("watermark.opacity"))
        #expect(error { $0.blank.footer = .value(PageRunningText(PageBand(center: [.text("")]))) } == .invalidValue("blank.footer.text"))
    }

    @Test func onlyNewValuesNeedFormat2() throws {
        let book = BuiltinPageStyles.book
        let old = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        #expect(old.contains("\"formatVersion\":1"))
        for key in ["bleed", "landscape", "index"] { #expect(!old.contains("\"\(key)\":")) }
        // The identity that releases before format 2 gave to the book.
        #expect(try book.pageIdentity() == "736d927e17466f91f223814660aee7f58d699780c1b487e7140def7d5a7b796e")

        var style = book
        style.bleed = .mm(3)
        style.landscape.margins = PageMargins(top: .mm(20), bottom: .mm(20), inside: .mm(15), outside: .mm(25))
        style.index.columns = PageColumns(count: 3, gap: .mm(5))
        #expect(try style.validated().formatVersion == 2)
        let read = try JSONDecoder().decode(PageStyle.self, from: JSONEncoder().encode(style))
        #expect(try read == style.validated())
        #expect(try read.pageIdentity() == style.pageIdentity() && style.pageIdentity() != book.pageIdentity())
        style.bleed = .mm(0)
        style.landscape = .init()
        style.index = .init()
        #expect(try style.validated().formatVersion == 1)
    }

    @Test func sectionsFollowTheBasePage() throws {
        let book = BuiltinPageStyles.book
        let wide = book.style(of: .landscape)
        #expect(wide.pageSize.width == .mm(240) && wide.margins == book.margins && wide.columns.count == 1)
        #expect(book.style(of: .index).columns.count == 2 && book.style(of: .index).pageSize.width == .mm(170))
        var turned = BuiltinPageStyles.a4Report
        turned.orientation = .landscape
        #expect(turned.style(of: .landscape).pageSize.width == .mm(297))

        // Margins that leave no room on the turned page turn with it.
        var high = book
        high.margins.top = .mm(80)
        high.margins.bottom = .mm(85)
        #expect(high.style(of: .landscape).margins.outside == .mm(80))
        #expect(high.style(of: .landscape).margins.inside == .mm(85))
        #expect(try high.validated() == high)
        var narrow = book
        narrow.margins.inside = .mm(120)
        #expect(narrow.style(of: .index).columns.count == 1)

        func error(_ change: (inout PageStyle) -> Void) -> PageStyleError? {
            var style = book
            change(&style)
            do { _ = try style.validated() } catch { return error as? PageStyleError }
            return nil
        }
        #expect(error { $0.bleed = .mm(-1) } == .invalidValue("bleed"))
        #expect(error { $0.bleed = .mm(30) } == .invalidValue("bleed"))
        #expect(error { $0.landscape.columns = PageColumns(count: 0) } == .invalidValue("landscape.columns.count"))
        #expect(error { $0.index.margins = PageMargins(top: .mm(2), bottom: .mm(20), inside: .mm(20), outside: .mm(20)) }
            == .invalidValue("index.gap"))
        #expect(error { $0.index.columns = PageColumns(count: 6, gap: .mm(20)) } == .noRoomForText)
    }

    @Test func moduleHasPagesForSections() throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        var style = BuiltinPageStyles.book
        let plain = try TypstPageProjector.module(for: style, theme: theme).source
        #expect(!plain.contains("bleed:"))
        #expect(plain.contains("chapter, 6mm, body, width: 240mm, height: 170mm,"))
        // Page columns take their gap from the rules around the page, not from those in it.
        #expect(plain.contains("place.y <= 24mm + 1pt and place.x <= 28mm + 1pt"))
        #expect(plain.contains("  set columns(gutter: gutter)\n  page(..setup, {"))
        style.bleed = .mm(3)
        style.index.columns = PageColumns(count: 3, gap: .mm(5))
        let print = try TypstPageProjector.module(for: style, theme: theme).source
        #expect(print.contains("    bleed: 3mm,"))
        #expect(print.contains("chapter, 5mm, body, width: 170mm, height: 240mm,"))
        #expect(TypstPageProjector.importLines().contains("page-landscape, page-index"))
    }

    @Test func identityFollowsTheContent() throws {
        let book = BuiltinPageStyles.book
        var changed = book
        changed.margins.top = .mm(25)
        #expect(try book.pageIdentity() == book.pageIdentity())
        #expect(try book.pageIdentity() != changed.pageIdentity())
    }

    @Test func documentNamesAPageStyleWithoutChangingTheTheme() throws {
        let overrides = try JSONDecoder().decode(
            DocumentStyleOverrides.self, from: Data(#"{"theme":"Petrol","page":"Book 170 × 240"}"#.utf8))
        #expect(BuiltinPageStyles.style(named: overrides.page) == BuiltinPageStyles.book)
        #expect(overrides.changesNothing)
        #expect(overrides.canonicalData == DocumentStyleOverrides().canonicalData)
        #expect(try ResolvedTheme(BuiltinThemes.all[0], overrides: overrides).styleIdentity == theme.styleIdentity)
    }

    @Test func moduleWritesGeometryAndOnlyWhatIsUsed() throws {
        let book = try TypstPageProjector.module(for: BuiltinPageStyles.book, theme: theme).source
        #expect(book.contains("width: 170mm, height: 240mm, margin: (top: 24mm, bottom: 30mm, inside: 20mm, outside: 28mm)"))
        #expect(book.contains("pagebreak(weak: true, to: \"odd\")"))
        #expect(!book.contains("background: context"))
        let a4 = try TypstPageProjector.module(for: BuiltinPageStyles.a4Report, theme: theme).source
        #expect(a4.contains("margin: (top: 25mm, bottom: 25mm, left: 22mm, right: 22mm)"))
        #expect(a4.contains("    header: none,"))
        #expect(!a4.contains("show heading.where(level: chapter-level)"))
        var invalid = BuiltinPageStyles.a4Report
        invalid.columns.count = 0
        #expect(throws: PageStyleError.invalidValue("columns.count")) {
            try TypstPageProjector.module(for: invalid, theme: theme)
        }
    }

    @Test func wordsCannotBecomeTypst() throws {
        #expect(TypstPageProjector.quoted("a\"b\\c\n#d") == ##""a\"b\\c\u{a}#d""##)
        var style = BuiltinPageStyles.a4Report
        style.name = "x\n#panic()"
        style.header = PageRunningText(PageBand(center: [.text("\") #panic(\"")]))
        let source = try TypstPageProjector.module(for: style, theme: theme).source
        #expect(!source.contains("\n#panic"))
        #expect(source.contains(##"[#"\") #panic(\""]"##))
        let lines = TypstPageProjector.importLines(info: .init(title: "A \"B\"", chapterLevel: 2), mode: .dark)
        #expect(lines.contains(#"page-style.with(mode: "dark", title: "A \"B\"", chapter-level: 2)"#))
    }

    @Test func missingValuesAndLowContrastAreReported() throws {
        let book = BuiltinPageStyles.book
        #expect(PageDocumentInfo().missing(for: book) == [.documentTitle])
        #expect(PageDocumentInfo(title: "T").missing(for: book).isEmpty)

        #expect(try TypstPageProjector.module(for: book, theme: theme).diagnostics.isEmpty)
        var low = book
        low.background = .muted
        low.cover.foreground = .accent
        let roles = try TypstPageProjector.module(for: low, theme: theme).diagnostics
            .filter { $0.mode == .light && $0.issue == .lowContrast }.map(\.role)
        #expect(roles == [.pageHeader, .pageNumber, .paper])
    }
}

@Suite("Format 5")
struct Format5Tests {
    @Test func pageRolesNeedFormat5AndOtherThemesKeepTheirs() throws {
        #expect(DocumentStyleRole.pageHeader.formatVersion == 5)
        #expect(DocumentStyleRole.alertCaution.formatVersion == 4)

        var theme = BuiltinThemes.all[0].customizedCopy()
        #expect(theme.formatVersion == 3)
        try theme.updateStyle(.pageHeader) { $0.foregroundRef = "color/accent" }
        #expect(theme.formatVersion == 5)
        #expect(try StyleTheme.decode(theme.jsonData()) == theme)
        #expect(try ResolvedTheme(theme).light.style(for: .pageHeader).foreground == ResolvedTheme(theme).light.accent)

        var old = theme
        old.formatVersion = 4
        #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }
    }

    @Test func savedThemesStayReadableForFormat4Apps() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ThemeLibrary(root: root)
        var theme = try library.save(BuiltinThemes.all[0].customizedCopy())
        #expect(theme.formatVersion == 4)
        try theme.updateStyle(.pageWatermark) { $0.foregroundRef = "color/ink" }
        #expect(try library.save(theme).formatVersion == 5)
    }

    @Test func viewsWithoutPagesDoNotChange() throws {
        var theme = BuiltinThemes.all[0].customizedCopy()
        let before = try ResolvedTheme(theme)
        try theme.updateStyle(.pageFooter) { $0.foregroundRef = "color/accent" }
        let after = try ResolvedTheme(theme)
        #expect(CSSThemeProjector.stylesheet(for: before, mode: .light) == CSSThemeProjector.stylesheet(for: after, mode: .light))
        #expect(TypstThemeProjector.module(for: before).source == TypstThemeProjector.module(for: after).source)
        #expect(before.diagnostics == after.diagnostics)
        #expect(before.styleIdentity != after.styleIdentity)
    }
}
