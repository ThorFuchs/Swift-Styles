import Foundation
import Testing

#if canImport(FoundationXML)
    import FoundationXML
#endif

@testable import DocumentStyles

@Suite("Page styles in Word and OpenDocument")
struct OfficePageTests {
    let theme = try! ResolvedTheme(BuiltinThemes.all[0])

    private func isWellFormed(_ xml: String) -> Bool { XMLParser(data: Data(xml.utf8)).parse() }

    @Test func wordSectionsCarryTheBook() throws {
        let parts = try DOCXPageProjector.parts(for: BuiltinPageStyles.book, theme: theme)
        let chapter = parts.sectionProperties(.chapter, isFirst: false)
        #expect(chapter.contains("<w:pgSz w:w=\"9638\" w:h=\"13606\"/>"))
        #expect(chapter.contains("<w:type w:val=\"oddPage\"/>"))
        #expect(chapter.contains("<w:titlePg/>"))
        #expect(parts.settings.contains("<w:mirrorMargins/><w:evenAndOddHeaders/>"))
        #expect(!parts.sectionProperties(.cover, isFirst: true).contains("titlePg"))
        // Every reference has its file.
        let all = DOCXPageParts.Section.allCases.flatMap { section in
            [false, true].map { parts.sectionProperties(section, isFirst: false, startsChapter: $0) }
        }.joined()
        for file in parts.files { #expect(all.contains("r:id=\"\(file.relationshipID)\"")) }
        #expect(all.components(separatedBy: "Reference ").count - 1 >= parts.files.count)
        for file in parts.files { #expect(isWellFormed(file.xml), "\(file.name)") }
    }

    @Test func singlePagesNeedNoMirroring() throws {
        let parts = try DOCXPageProjector.parts(for: BuiltinPageStyles.a4Report, theme: theme)
        #expect(!parts.settings.contains("mirrorMargins"))
        #expect(!parts.sectionProperties(.text, isFirst: true).contains("w:type=\"even\""))
        #expect(try ODTPageProjector.parts(for: BuiltinPageStyles.a4Report, theme: theme).chapterMaster == nil)
    }

    @Test func onlyTheFirstSectionSetsTheNumber() throws {
        var style = BuiltinPageStyles.a4Report
        style.numbering = PageNumbering(style: .lowerRoman, start: 5)
        let word = try DOCXPageProjector.parts(for: style, theme: theme)
        #expect(word.sectionProperties(.text, isFirst: true).contains("w:fmt=\"lowerRoman\" w:start=\"5\""))
        #expect(!word.sectionProperties(.text, isFirst: false).contains("w:start"))
        #expect(try ODTPageProjector.parts(for: style, theme: theme).firstPageNumber == 5)
    }

    @Test func bindingOnTheRightSwapsTheMargins() throws {
        var style = BuiltinPageStyles.book
        style.binding = .right
        let section = try DOCXPageProjector.parts(for: style, theme: theme).sectionProperties(.text, isFirst: true)
        #expect(section.contains("w:right=\"1134\""))
        #expect(section.contains("w:left=\"1587\""))
    }

    @Test func openDocumentHasAMasterPageForEachKind() throws {
        var style = BuiltinPageStyles.book
        style.watermark = PageWatermark(text: "A & \"B\"")
        let parts = try ODTPageProjector.parts(for: style, theme: theme)
        for master in [parts.coverMaster, parts.textMaster, parts.chapterMaster!, "PageStyleText"] {
            #expect(parts.masterStyles.contains("style:name=\"\(master)\""))
            #expect(parts.automaticStyles.contains("style:name=\"\(master)Layout\""))
        }
        #expect(parts.automaticStyles.contains("style:page-usage=\"mirrored\""))
        #expect(!parts.pictures.isEmpty)
        for picture in parts.pictures {
            #expect(isWellFormed(String(decoding: picture.data, as: UTF8.self)))
            #expect(parts.automaticStyles.contains("xlink:href=\"\(picture.path)\""))
        }
    }

    @Test func partsOfADocumentHavePagesOfTheirOwn() throws {
        var style = BuiltinPageStyles.book
        style.index.columns = PageColumns(count: 3, gap: .mm(5))
        let word = try DOCXPageProjector.parts(for: style, theme: theme)
        let wide = word.sectionProperties(.landscape, isFirst: false)
        #expect(wide.contains("w:w=\"13606\" w:h=\"9638\""))
        #expect(wide.contains("<w:type w:val=\"nextPage\"/>") && !wide.contains("titlePg"))
        let opener = word.sectionProperties(.landscape, isFirst: false, startsChapter: true)
        #expect(opener.contains("<w:type w:val=\"oddPage\"/>") && opener.contains("<w:titlePg/>"))
        #expect(word.sectionProperties(.index, isFirst: false).contains("w:num=\"3\""))
        let after = word.sectionProperties(.continuation, isFirst: false)
        #expect(after.contains("<w:type w:val=\"nextPage\"/>") && after.contains("w:w=\"9638\""))

        let text = try ODTPageProjector.parts(for: style, theme: theme)
        for section in PageSection.allCases {
            for master in [text.master(of: section), text.master(of: section, startsChapter: true)] {
                #expect(text.masterStyles.contains("style:name=\"\(master)\""))
                #expect(text.automaticStyles.contains("style:name=\"\(master)Layout\""))
            }
        }
        #expect(text.masterStyles.contains("style:name=\"\(text.continuationMaster)\""))
        let report = try ODTPageProjector.parts(for: BuiltinPageStyles.a4Report, theme: theme)
        #expect(report.master(of: .index, startsChapter: true) == report.master(of: .index))
    }

    @Test func wordsCannotBecomeMarkup() throws {
        var style = BuiltinPageStyles.a4Report
        style.header = PageRunningText(PageBand(inside: [.documentTitle], outside: [.text(" two  spaces ")]))
        style.watermark = PageWatermark(text: "\"/><x>")
        let info = PageDocumentInfo(title: "<a> & \"b\"\u{1}")
        let word = try DOCXPageProjector.parts(for: style, theme: theme, info: info)
        for file in word.files { #expect(isWellFormed(file.xml)) }
        #expect(word.files.contains { $0.xml.contains("&lt;a&gt; &amp; ") })
        let text = try ODTPageProjector.parts(for: style, theme: theme, info: info)
        #expect(text.masterStyles.contains("&lt;a&gt; &amp; "))
        #expect(text.masterStyles.contains("<text:s/>two<text:s text:c=\"2\"/>spaces<text:s/>"))
    }

    @Test func differencesAreReported() throws {
        let plain = BuiltinPageStyles.a4Report
        #expect(try DOCXPageProjector.parts(for: plain, theme: theme).losses.isEmpty)
        var style = BuiltinPageStyles.book
        style.numbering.start = 4
        style.header = PageRunningText(PageBand(inside: [.sectionTitle], outside: [.pageCount]))
        let word = try DOCXPageProjector.parts(for: style, theme: theme).losses.map(\.part)
        #expect(word.contains("blank"))
        #expect(word.contains("numbering.start"))
        #expect(word.contains("footer.page-count"))
        #expect(word.contains("header.section-title"))
        let text = try ODTPageProjector.parts(for: style, theme: theme).losses.map(\.part)
        #expect(text.contains("header.title"))
        #expect(!word.contains("bleed") && !text.contains("bleed"))
        style.bleed = .mm(3)
        #expect(try DOCXPageProjector.parts(for: style, theme: theme).losses.map(\.part).contains("bleed"))
        #expect(try ODTPageProjector.parts(for: style, theme: theme).losses.map(\.part).contains("bleed"))
        style.headerGap = style.margins.top
        #expect(try ODTPageProjector.parts(for: style, theme: theme).losses.map(\.part).contains("headerGap"))
    }

    @Test func invalidStylesAreRefused() {
        var style = BuiltinPageStyles.book
        style.columns.count = 0
        #expect(throws: PageStyleError.invalidValue("columns.count")) { try DOCXPageProjector.parts(for: style, theme: theme) }
        #expect(throws: PageStyleError.invalidValue("columns.count")) { try ODTPageProjector.parts(for: style, theme: theme) }
    }
}
