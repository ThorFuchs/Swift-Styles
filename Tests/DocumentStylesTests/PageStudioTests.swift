import Foundation
import Testing

@testable import DocumentStyles

@Suite("Page studio")
struct PageStudioTests {
    private func library() -> PageStyleLibrary {
        PageStyleLibrary(root: FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID())"))
    }

    @Test func builtinStylesAreOnlyCopied() throws {
        var studio = PageStudio(library: library(), selection: BuiltinPageStyles.book.id)
        studio.edit { $0.name = "Changed" }
        #expect(studio.style == BuiltinPageStyles.book)
        #expect(throws: PageStyleLibraryError.builtin) { try studio.save() }
        #expect(throws: PageStyleLibraryError.builtin) { try studio.remove() }

        studio.duplicate()
        #expect(studio.style.name == "Book 170 × 240 Copy")
        #expect(studio.library.personalStyles().isEmpty)
        try studio.save()
        #expect(studio.style.revision == 1)
        #expect(!studio.hasUnsavedChanges)
        #expect(studio.library.style(named: "book 170 × 240 copy") == studio.style)
        #expect(studio.library.style(named: studio.style.id.uuidString) == studio.style)
        studio.select(BuiltinPageStyles.book.id)
        studio.duplicate()
        #expect(studio.style.name == "Book 170 × 240 Copy 2")
    }

    @Test func typingIsOneUndoStep() throws {
        var studio = PageStudio(library: library())
        studio.duplicate()
        let start = studio.style
        for name in ["R", "Re", "Rep"] { studio.edit("name") { $0.name = name } }
        studio.edit { $0.columns.count = 2 }
        studio.undo()
        #expect(studio.style.name == "Rep" && studio.style.columns.count == 1)
        studio.undo()
        #expect(studio.style == start && !studio.draft.canUndo)
        studio.redo()
        studio.redo()
        #expect(studio.style.columns.count == 2 && !studio.draft.canRedo)
        studio.edit("name") { $0.name = "Again" }
        studio.undo()
        #expect(studio.style.name == "Rep")
    }

    @Test func anInvalidDraftSaysWhyAndIsNotSaved() throws {
        var studio = PageStudio(library: library())
        studio.duplicate()
        try studio.save()
        let saved = studio.style
        studio.edit { $0.margins.inside = .mm(200) }
        #expect(studio.draft.problem == .noRoomForText)
        #expect(!studio.canSave)
        #expect(throws: PageStyleError.noRoomForText) { try studio.save() }
        #expect(studio.library.style(saved.id) == saved)
        #expect(studio.style.margins.inside == .mm(200))
        studio.revert()
        #expect(studio.style == saved)
    }

    @Test func draftsSurviveSelectingAnotherStyle() throws {
        var studio = PageStudio(library: library())
        studio.duplicate()
        let id = studio.selection
        studio.edit { $0.name = "Mine" }
        studio.select(BuiltinPageStyles.book.id)
        #expect(studio.hasUnsavedChanges && studio.hasChanges(id))
        studio.select(id)
        #expect(studio.style.name == "Mine")
        studio.revert()
        #expect(!studio.styles.contains { $0.id == id })
        #expect(studio.selection == BuiltinPageStyles.a4Report.id)
    }

    @Test func aSecondWindowCannotOverwriteTheFirst() throws {
        var first = PageStudio(library: library())
        first.duplicate()
        try first.save()
        var second = PageStudio(library: first.library, selection: first.selection)
        first.edit { $0.columns.count = 2 }
        second.edit { $0.columns.count = 3 }
        try first.save()
        #expect(throws: PageStyleLibraryError.revisionConflict(expected: 1, found: 2)) { try second.save() }
        #expect(second.style.columns.count == 3)
        #expect(first.library.style(first.selection)?.columns.count == 2)
        second.revert()
        #expect(second.style.columns.count == 2)

        // Another window removes the style: the draft stays and can be saved.
        second.edit { $0.columns.count = 4 }
        try first.remove()
        second.reload()
        #expect(second.style.columns.count == 4)
        try second.save()
        #expect(first.library.style(second.selection)?.columns.count == 4)
    }

    @Test func aFileOfALaterReleaseIsKept() throws {
        let library = library()
        var style = try library.save(BuiltinPageStyles.book.customizedCopy())
        let file = library.url(of: style.id)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object["formatVersion"] = 99
        let later = try JSONSerialization.data(withJSONObject: object)
        try later.write(to: file)
        style.name = "Older"
        #expect(throws: PageStyleLibraryError.unreadableFile(file.lastPathComponent)) { try library.save(style) }
        #expect(throws: PageStyleError.unsupportedFormat(99)) { try library.importStyle(at: file) }
        #expect(try Data(contentsOf: file) == later)
        #expect(library.unreadableFiles() == [file.lastPathComponent])
    }

    @Test func importsNeverReplaceAStyle() throws {
        let library = library()
        var studio = PageStudio(library: library)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        var style = BuiltinPageStyles.a4Report.customizedCopy(name: "Shared")
        style.revision = 7
        try style.jsonData().write(to: file)
        try studio.importStyle(at: file)
        #expect(studio.style.id == style.id && studio.style.revision == 1)
        try studio.importStyle(at: file)
        #expect(studio.style.id != style.id)
        try BuiltinPageStyles.book.jsonData().write(to: file)
        try studio.importStyle(at: file)
        #expect(studio.isEditable && studio.style.id != BuiltinPageStyles.book.id)
        #expect(library.personalStyles().count == 3)
    }

    @Test func oneSideDropsWhatOnlyTwoSidesHave() throws {
        var style = BuiltinPageStyles.book
        style.opener.footer = .value(PageRunningText(PageBand(center: [.pageNumber]), verso: PageBand(center: [.author])))
        style.setSides(.single)
        #expect(try style.validated() == style)
        #expect(style.chapterStart == .newPage && style.header?.verso == nil)
        #expect(style.header?.recto == BuiltinPageStyles.book.header?.recto)
    }

    @Test func lengthsConvertToRoundValues() {
        #expect(PageLength.inch(1).converted(to: .mm) == .mm(25.4))
        #expect(PageLength.mm(25).converted(to: .inch) == .inch(0.984))
        #expect(PageLength.pt(36).converted(to: .inch) == .inch(0.5))
        #expect(PageLength.mm(3.14159).converted(to: .mm) == .mm(3.14159))
    }

    @Test func theSketchFollowsTheKindsAndSidesOfPages() throws {
        let style = BuiltinPageStyles.book
        let pages = PageSketch.sample(of: style)
        #expect(pages.map(\.kind) == [.cover, .blank, .opener, .text, .text, .blank, .opener, .landscape, .index])
        #expect(pages[7].width == PageLength.mm(240).points && pages[7].columns.count == 1)
        #expect(pages[7].header?.left == "Document Title" && pages[8].columns.count == 2)
        #expect(pages[0].background == .accent && pages[0].foreground == .paper && pages[0].footer == nil)
        #expect(pages[1].header == nil && pages[1].footer == nil)
        #expect(pages[2].header == nil && pages[2].footer?.center == "3")
        // Outside is left on verso and right on recto.
        #expect(pages[3].isVerso && pages[3].header?.left == "Document Title" && pages[3].footer?.left == "4")
        #expect(pages[4].header?.right == "Chapter 1" && pages[4].footer?.right == "5")
        #expect(pages[3].columns[0].x == PageLength.mm(28).points)
        #expect(pages[4].columns[0].x == PageLength.mm(20).points)
        #expect(pages[4].header?.edge == PageLength.mm(24).points - PageLength.mm(8).points)
        #expect(
            PageSketch.spreads(pages, in: style).map { $0.map { $0?.page } } == [[nil, 1], [2, 3], [4, 5], [6, 7], [8, 9]])

        var right = style
        right.binding = .right
        let mirrored = PageSketch.sample(of: right)
        #expect(mirrored[3].footer?.right == "4")
        #expect(PageSketch.spreads(mirrored, in: right).map { $0.map { $0?.page } } == [[1, nil], [3, 2], [5, 4], [7, 6], [9, 8]])
    }

    @Test func theSketchShowsColumnsNumbersAndWatermark() throws {
        var style = BuiltinPageStyles.a4Report
        style.columns = PageColumns(count: 2, gap: .pt(10))
        style.numbering = PageNumbering(style: .upperRoman, start: 9)
        style.footer = PageRunningText(PageBand(center: [.pageNumber, .text(" / "), .pageCount]))
        style.watermark = PageWatermark(text: "Draft")
        style.blank.watermark = .remove
        let pages = PageSketch.sample(of: style)
        #expect(pages[1].footer?.center == "X / XIII")
        #expect(pages[0].watermark == nil && pages[1].watermark?.text == "Draft")
        #expect(pages[0].columns.count == 1 && pages[1].columns.count == 2)
        let (first, second) = (pages[1].columns[0], pages[1].columns[1])
        #expect(abs(second.x - first.x - first.width - 10) < 1e-9)
        #expect(abs(second.x + second.width - (pages[1].width - style.margins.outside.points)) < 1e-9)
        style.margins.inside = .mm(500)
        #expect(PageSketch.sample(of: style).isEmpty)
    }
}
