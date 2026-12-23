// SPDX-License-Identifier: Apache-2.0
// Assigning styles on the Petrol example: one role or every use, inherit, remove and reset.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

private func draft() throws -> StyleProjectDraft { StyleProjectDraft(sources: try Petrol.sources()) }

@Test func everyRoleShowsItsStyleAndWhereEachValueComesFrom() throws {
    let studio = try draft().roleStudio()
    #expect(RoleStudio.roles.count == DocumentStyleRole.allCases.count - 1)
    #expect(studio.styles == ["headerBand", "headline", "prose", "reading"])
    #expect(studio.style(for: .h1) == "headline" && studio.style(for: .h2) == nil)
    #expect(studio.value(.typography, of: "headline") == .init(value: "font.heading.1", origin: .style("headline")))
    #expect(studio.value(.foreground, of: "headline") == .init(value: "color.ink", origin: .style("reading")))
    #expect(studio.inheritedValue(.typography, of: "headline") == .init(value: "font.body", origin: .style("reading")))
    #expect(studio.value(.surface, of: "headline").origin == .profile)
    #expect(studio.value(.font, of: nil).origin == .profile)
    #expect(studio.roles(using: "reading") == [.body, .h1, .paragraph])
    #expect(!studio.ownsStyle(.body), "other styles inherit from reading")
    #expect(studio.ownsStyle(.h1))
    #expect(RoleStudio.properties(for: .tableHeaderRow) == [.surface])
    #expect(studio.candidates(for: .foreground) == ["color.ink", "color.paper", "color.pattern"])
    #expect(studio.candidates(for: .typography) == ["font.body", "font.heading.1"])
    #expect(studio.candidates(for: .spaceAfter) == ["pattern.cell", "space.paragraph"])
    #expect(studio.candidates(for: .surface) == ["surface.header"])
}

/// The view and the compiler must agree on the origin of every value.
@Test func originsMatchTheCompiler() throws {
    var draft = try draft()
    try draft.assignStyle("headline", to: .h2)
    try draft.setRoleProperty(.foreground, for: .h2, to: .value("color.pattern"))
    try draft.setRoleProperty(.spaceAfter, for: .paragraph, to: .remove)
    let studio = try draft.roleStudio()
    let compiled = try draft.sources.compile()
    #expect(compiled.roles.count == 5)
    for resolution in compiled.roles {
        let role = try #require(DocumentStyleRole(rawValue: resolution.role))
        let style = try #require(studio.style(for: role))
        #expect(studio.chain(style) == resolution.chain)
        for property in RoleStudio.properties(for: role) {
            let value = studio.value(property, of: style)
            let source = resolution.properties[property.rawValue]
            #expect(value.value == source?.source, "\(role) \(property)")
            if let source { #expect(value.origin == .style(source.style)) }
        }
    }
}

@Test func assigningAStyleReachesCSSAndTypst() throws {
    var draft = try draft()
    try draft.assignStyle("headline", to: .h2)
    let light = try draft.sources.compile().resolved.light
    #expect(light.style(for: .h2).size == light.style(for: .h1).size)
    try draft.setRoleProperty(.foreground, for: .h2, to: .value("color.pattern"))
    let compiled = try draft.sources.compile()
    #expect(compiled.resolved.light.style(for: .h2).foreground?.hex == "#C6D3D5")
    #expect(compiled.resolved.light.style(for: .h1).foreground?.hex == "#0B3C44")
    #expect(try compiled.css(mode: .light).source.contains("#C6D3D5"))
    #expect(try compiled.typst(availableFamilies: ["Source Sans 3"]).theme.source.uppercased().contains("#C6D3D5"))

    try draft.assignStyle(nil, to: .h2)
    #expect(try draft.roleStudio().style(for: .h2) == nil)
    #expect(try draft.roleStudio().unusedStyles == ["heading-2"], "taking a style away keeps it")
}

@Test func aChangeForOneRoleGivesItItsOwnStyleInOneStep() throws {
    let original = try Petrol.sources()
    var draft = try draft()
    try draft.assignStyle("prose", to: .listItem)
    let assigned = draft.sources
    try draft.setRoleProperty(.foreground, for: .listItem, to: .value("color.pattern"))
    var studio = try draft.roleStudio()
    #expect(studio.style(for: .listItem) == "list-item" && studio.style(for: .paragraph) == "prose")
    #expect(studio.chain("list-item") == ["list-item", "prose", "reading"])
    #expect(studio.sheet.resourceNames["color.pattern"] == "pattern")
    let compiled = try draft.sources.compile()
    #expect(compiled.resolved.light.style(for: .paragraph).foreground?.hex != "#C6D3D5")

    // The role now owns the style: the next change edits it in place.
    try draft.setRoleProperty(.typography, for: .listItem, to: .value("font.heading.1"))
    studio = try draft.roleStudio()
    #expect(studio.styles.count == 5 && studio.field(.typography, of: "list-item") == .value("font.heading.1"))
    try draft.undo()
    try draft.undo()
    #expect(draft.sources == assigned)
    try draft.undo()
    #expect(draft.sources == original && !draft.hasChanges)
}

@Test func aRoleWithoutAStyleGetsOneThatSetsOnlyTheChange() throws {
    var draft = try draft()
    try draft.setRoleProperty(.foreground, for: .link, to: .value("color.pattern"))
    let studio = try draft.roleStudio()
    #expect(studio.sheet.styles["link"] == StyleDefinition(foreground: .value("color.pattern")))
    #expect(try draft.sources.compile().resolved.light.style(for: .link).foreground?.hex == "#C6D3D5")
}

@Test func aChangeToTheStyleReachesEveryUse() throws {
    var draft = try draft()
    try draft.setStyleProperty(.foreground, of: "reading", to: .value("color.pattern"))
    let light = try draft.sources.compile().resolved.light
    for role in try draft.roleStudio().roles(using: "reading") {
        #expect(light.style(for: role).foreground?.hex == "#C6D3D5", "\(role)")
    }
}

@Test func inheritRemoveAndSetAreDifferent() throws {
    var draft = try draft()
    try draft.setRoleProperty(.spaceAfter, for: .paragraph, to: .remove)
    #expect(draft.sources.styles["styles"]?["prose"]?["spaceAfter"] == .null)
    #expect(try draft.roleStudio().value(.spaceAfter, of: "prose").origin == .removed(by: "prose"))
    #expect(try draft.sources.compile().roles.first { $0.role == "paragraph" }?.properties["spaceAfter"] == nil)

    try draft.setRoleProperty(.spaceAfter, for: .paragraph, to: .inherit)
    #expect(draft.sources.styles["styles"]?["prose"]?["spaceAfter"] == nil)
    #expect(try draft.roleStudio().value(.spaceAfter, of: "prose").origin == .profile)
}

@Test func anEditThatChangesNothingIsNotRecorded() throws {
    var draft = try draft()
    try draft.assignStyle("headline", to: .h1)
    try draft.setRoleProperty(.typography, for: .h1, to: .value("font.heading.1"))
    try draft.setRoleProperty(.foreground, for: .body, to: .inherit)
    try draft.setStyleParent("prose", to: "reading")
    try draft.setPaperColor("color.paper")
    #expect(!draft.hasChanges)
}

@Test func refusedAssignmentsLeaveTheDraftAlone() throws {
    var draft = try draft()
    #expect(throws: StyleAssignmentError.roleReserved("document.paper")) { try draft.assignStyle("reading", to: .paper) }
    #expect(throws: StyleAssignmentError.styleNotFound("none")) { try draft.assignStyle("none", to: .h2) }
    #expect(throws: StyleAssignmentError.styleCycle("reading")) { try draft.setStyleParent("reading", to: "prose") }
    #expect(throws: StyleAssignmentError.styleCycle("prose")) { try draft.setStyleParent("prose", to: "prose") }
    #expect(throws: StyleAssignmentError.styleInUse("reading")) { try draft.removeStyle("reading") }
    #expect(throws: StyleAssignmentError.styleExists("prose")) { try draft.createStyle("prose") }
    #expect(throws: StyleAssignmentError.invalidStyleName(" ")) { try draft.createStyle(" ") }
    #expect(throws: StyleAssignmentError.propertyNotAllowed(property: "font", role: "table.header-row")) {
        try draft.setRoleProperty(.font, for: .tableHeaderRow, to: .value("sans.source"))
    }
    #expect(throws: StyleAssignmentError.valueNotFound(property: "foreground", value: "space.paragraph")) {
        try draft.setStyleProperty(.foreground, of: "reading", to: .value("space.paragraph"))
    }
    #expect(!draft.hasChanges)
}

@Test func stylesCanBeCreatedMovedAndRemoved() throws {
    var draft = try draft()
    try draft.createStyle("note", inherits: "reading")
    try draft.setStyleParent("note", to: "prose")
    #expect(try draft.roleStudio().chain("note") == ["note", "prose", "reading"])
    try draft.setStyleParent("note", to: nil)
    #expect(try draft.roleStudio().chain("note") == ["note"])
    try draft.removeStyle("note")
    #expect(draft.sources == (try Petrol.sources()))
    #expect(try draft.createStyle(for: .h2) == "heading-2")
    #expect(try draft.createStyle(for: .h2) == "heading-2-2")
    #expect(try draft.roleStudio().chain("heading-2-2") == ["heading-2-2", "heading-2"])
}

@Test func newResourceNamesAreUniqueAndExistingOnesStay() throws {
    var sources = try Petrol.sources()
    try sources.styles.set(["resourceNames", "other.token"], to: .string("pattern"))
    var draft = StyleProjectDraft(sources: sources)
    try draft.setRoleProperty(.foreground, for: .link, to: .value("color.pattern"))
    let names = try draft.roleStudio().sheet.resourceNames
    #expect(names["color.pattern"] == "color-pattern" && names["other.token"] == "pattern" && names["color.ink"] == "ink")
}

@Test func unknownMembersSurviveEverySave() throws {
    var sources = try Petrol.sources()
    try sources.styles.set(["x-note"], to: .string("keep"))
    try sources.styles.set(["styles", "prose", "x-origin"], to: .string("keep"))
    try sources.styles.set(["assignments", "custom.role"], to: .string("prose"))
    var draft = StyleProjectDraft(sources: sources)
    try draft.setRoleProperty(.foreground, for: .paragraph, to: .value("color.pattern"))
    try draft.assignStyle("prose", to: .quote)
    #expect(draft.sources.styles["x-note"]?.stringValue == "keep")
    #expect(draft.sources.styles["styles"]?["prose"]?["x-origin"]?.stringValue == "keep")
    #expect(draft.sources.styles["assignments"]?["custom.role"]?.stringValue == "prose")
}

@Test func anAliasTokenCanBeAssigned() throws {
    var sources = try Petrol.sources()
    for mode in ["light", "dark"] {
        var context = try #require(sources.resolver["modifiers"]?["mode"]?["contexts"]?[mode]?.arrayValue)
        try context[0].set(["color", "accent"], to: .object(["$type": .string("color"), "$value": .string("{color.ink}")]))
        try sources.resolver.set(["modifiers", "mode", "contexts", mode], to: .array(context))
    }
    var draft = StyleProjectDraft(sources: sources)
    try draft.setRoleProperty(.foreground, for: .link, to: .value("color.accent"))
    #expect(try draft.sources.compile().resolved.light.style(for: .link).foreground?.hex == "#0B3C44")
}

/// Every token swap on page and body must compile, also when page and text swap colors.
@Test func pageAndTextCanUseAnyColorToken() throws {
    let tokens: [TokenPath] = ["color.ink", "color.paper", "color.pattern"]
    let expected = try Petrol.compile().tokens[.light]
    for page in tokens {
        for text in tokens {
            var draft = try draft()
            try draft.setPaperColor(page)
            try draft.setStyleProperty(.foreground, of: "reading", to: .value(text.description))
            let compiled = try draft.sources.compile()
            #expect(compiled.tokens[.light]?.color(page) == expected?.color(page))
            let hex = { (path: TokenPath) in StudioTokens(draft.sources)[path]?.slots[.light].flatMap { StudioColor.hex(of: $0.value) } }
            #expect(compiled.resolved.light.paper.hex == hex(page), "page \(page), text \(text)")
            #expect(compiled.resolved.light.style(for: .body).foreground?.hex == hex(text), "page \(page), text \(text)")
            let names = try draft.roleStudio().sheet.resourceNames
            #expect(Set(names.values).count == names.count)
        }
    }
    var back = try draft()
    try back.setPaperColor("color.pattern")
    try back.setPaperColor("color.paper")
    #expect(try back.roleStudio().sheet.resourceNames["color.paper"] == "paper")
}

@Test func assignmentsSurviveSaveAndReopen() throws {
    let library = try StyleLibrary.create(at: try Petrol.temporaryDirectory())
    try library.add("petrol", sources: try Petrol.sources())
    try library.assign("report", to: "petrol")
    try library.assign("letter", to: "petrol")
    var session = try library.session(for: "report")
    try session.draft.setRoleProperty(.foreground, for: .h2, to: .value("color.pattern"))
    let saved = session.draft.sources
    _ = try library.apply(session, scope: .onlyHere)
    #expect(try library.session(for: "report").draft.sources == saved)
    #expect(try library.session(for: "letter").draft.roleStudio().style(for: .h2) == nil)
}
