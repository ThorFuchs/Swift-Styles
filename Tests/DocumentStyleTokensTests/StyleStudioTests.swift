// SPDX-License-Identifier: Apache-2.0
// Style Studio on the Petrol example: two documents share one project, two windows edit it,
// “Only here” and “For all uses”, validation before any write, cancel and template copies.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

private func library() throws -> StyleLibrary {
    let library = try StyleLibrary.create(at: try Petrol.temporaryDirectory())
    try library.add("petrol", sources: try Petrol.sources())
    try library.assign("report", to: "petrol")
    try library.assign("letter", to: "petrol")
    return library
}

private let darkInk: JSONValue = .object([
    "colorSpace": .string("srgb"), "components": .array([0.811765, 0.905882, 0.913725].map(JSONValue.number)),
    "alpha": .number(1), "hex": .string("#CFE7E9"),
])

@Test func allUsagesChangesEveryDocument() throws {
    let library = try library()
    var session = try library.session(for: "report")
    #expect(session.usages == ["letter", "report"] && session.otherUsages == ["letter"])
    try session.draft.setToken("color.ink", context: ("mode", "dark"), value: darkInk)
    #expect(session.hasChanges)

    let preview = session.preview()
    #expect(preview.canApply && preview.compiled?.resolved.dark.ink.hex == "#CFE7E9")
    #expect(preview.css[.light] != nil && preview.css[.dark]?.contains("#CFE7E9") == true && preview.typst != nil)

    let result = try library.apply(session, scope: .allUsages)
    #expect(result == StyleStudioResult(project: "petrol", revision: 1, documents: ["letter", "report"]))
    let letter = try library.session(for: "letter")
    #expect(try letter.draft.sources.compile().resolved.dark.ink.hex == "#CFE7E9")
}

@Test func onlyHereGivesTheDocumentItsOwnCopy() throws {
    let library = try library()
    var session = try library.session(for: "report")
    try session.draft.setToken("space.paragraph", value: .object(["value": .number(12), "unit": .string("px")]))
    let result = try library.apply(session, scope: .onlyHere)
    #expect(result == StyleStudioResult(project: "petrol-report", revision: 0, documents: ["report"]))
    #expect(try library.project(for: "report") == "petrol-report")
    #expect(try library.project(for: "letter") == "petrol")
    #expect(try library.origin(of: "petrol-report") == StyleProjectOrigin(kind: "project", name: "petrol", source: "0"))

    // The shared project and the other document are untouched.
    #expect(try library.store("petrol").revision() == 0)
    #expect(try library.session(for: "letter").draft.sources == (try Petrol.sources()))
    let reopened = try StyleLibrary(directory: library.directory).session(for: "report")
    #expect(try reopened.draft.sources.compile().resolved.light.style(for: .paragraph).layout.after == ThemeLength(0.75, .rem))

    // With no other use, “Only here” saves in place.
    var again = reopened
    try again.draft.setToken("space.paragraph", value: .object(["value": .number(10), "unit": .string("px")]))
    #expect(try library.apply(again, scope: .onlyHere).project == "petrol-report")
    #expect(try library.store("petrol-report").revision() == 1)
}

@Test func twoWindowsCannotOverwriteEachOther() throws {
    let library = try library()
    var first = try library.session(for: "report")
    var second = try library.session(for: "letter")
    try first.draft.setToken("color.ink", context: ("mode", "dark"), value: darkInk)
    try second.draft.setToken("space.paragraph", value: .object(["value": .number(12), "unit": .string("px")]))

    try library.apply(first, scope: .allUsages)
    #expect(throws: StyleProjectError.revisionConflict(expected: 0, found: 1)) {
        try library.apply(second, scope: .allUsages)
    }
    // The second window keeps its draft and can still go its own way.
    #expect(second.hasChanges)
    #expect(try library.apply(second, scope: .onlyHere).project == "petrol-letter")
    #expect(try library.session(for: "report").draft.sources.compile().resolved.dark.ink.hex == "#CFE7E9")
}

@Test func anInvalidDraftWritesNothing() throws {
    let library = try library()
    var session = try library.session(for: "report")
    try session.draft.setTile("surface.header", pattern: "stripes.pinstripe")  // needs a secondary channel
    let preview = session.preview()
    #expect(!preview.canApply && preview.errors.map(\.code) == ["tile-channel-missing"])
    let index = try Data(contentsOf: library.directory.appendingPathComponent(StyleLibrary.indexFile))
    for scope in [StyleStudioScope.allUsages, .onlyHere] {
        #expect(throws: StyleLibrary.Failure.self) { try library.apply(session, scope: scope) }
    }
    #expect(try Data(contentsOf: library.directory.appendingPathComponent(StyleLibrary.indexFile)) == index)
    #expect(try library.store("petrol").revision() == 0 && library.projects == ["petrol"])

    session.cancel()
    #expect(!session.hasChanges && session.preview().canApply)
}

@Test func templatesAreEditedAsPersonalCopies() throws {
    let library = try StyleLibrary.create(at: try Petrol.temporaryDirectory())
    let template = StyleTemplate(name: "Petrol", sources: try Petrol.sources())
    try library.copy(template, as: "my-petrol")
    try library.assign("notes", to: "my-petrol")
    #expect(try library.origin(of: "my-petrol") == StyleProjectOrigin(kind: "template", name: "Petrol", source: template.digest))

    var session = try library.session(for: "notes")
    try session.draft.setTypography("font.heading.1", "fontSize", value: .object(["value": .number(28), "unit": .string("px")]))
    try library.apply(session, scope: .allUsages)
    #expect(template.sources == (try Petrol.sources()))
    #expect(template.digest == StyleTemplate(name: "Petrol", sources: try Petrol.sources()).digest)
    #expect(throws: StyleLibrary.Failure.projectExists("my-petrol")) { try library.copy(template, as: "my-petrol") }
}

@Test func switchingDocumentsOpensTheirOwnProject() throws {
    let library = try library()
    try library.add("plain", sources: try Petrol.sources())
    try library.assign("memo", to: "plain")
    #expect(try library.session(for: "memo").project == "plain")
    #expect(try library.session(for: "report").project == "petrol")
    #expect(throws: StyleLibrary.Failure.unknownDocument("missing")) { try library.session(for: "missing") }
    #expect(throws: StyleLibrary.Failure.unknownProject("none")) { try library.assign("memo", to: "none") }
}

@Test func anUnchangedDraftWritesNothing() throws {
    let library = try library()
    let session = try library.session(for: "report")
    #expect(try library.apply(session, scope: .onlyHere).project == "petrol")
    #expect(try library.store("petrol").revision() == 0 && library.projects == ["petrol"])
}

@Test func importsBecomeNewProjectsAndNeverReplaceOne() throws {
    let library = try library()
    var session = try library.session(for: "report")
    try session.draft.setToken("color.ink", context: ("mode", "dark"), value: darkInk)
    try library.apply(session, scope: .allUsages)
    let data = try library.exportData("petrol")

    #expect(try library.importProject(data) == "petrol-2")
    #expect(try library.importProject(data) == "petrol-3")
    #expect(try library.origin(of: "petrol-2") == StyleProjectOrigin(kind: "import", name: "petrol", source: "1"))
    #expect(try library.store("petrol-2").open().sources == (try library.store("petrol").open().sources))
    #expect(try library.store("petrol").revision() == 1)

    #expect(throws: StyleLibrary.Failure.importUnreadable) { try library.importProject(Data("{}".utf8)) }
    #expect(throws: StyleLibrary.Failure.importTooLarge) {
        try library.importProject(Data(count: StyleProjectFile.maximumBytes + 1))
    }
    // A file that does not compile is refused before anything is written.
    var broken = try JSONDecoder().decode(StyleProjectFile.self, from: data)
    try broken.resources.set(["paints", "surface.header", "pattern"], to: .string("TIL-9999"))
    #expect(throws: StyleLibrary.Failure.self) { try library.importProject(JSONEncoder().encode(broken)) }
    #expect(library.projects == ["petrol", "petrol-2", "petrol-3"])
}
