// SPDX-License-Identifier: Apache-2.0
// The Color and Scale studios: each mode writes where the token lives, shared tokens are marked.
import DesignTokensCore
import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

@Test func petrolListsColorsPerModeAndAScale() throws {
    let view = StudioTokens(try Petrol.sources())
    #expect(view.axis == "mode")
    #expect(view.colors.map(\.id) == ["color.ink", "color.paper", "color.pattern"])
    #expect(view.colors.allSatisfy { !$0.isShared && $0.slots[.light]?.context == "light" && $0.slots[.dark]?.context == "dark" })
    #expect(view.scale.map(\.id) == ["font.body", "font.heading.1", "pattern.cell", "space.paragraph"])
    #expect(view.scale.allSatisfy { $0.isShared })
    #expect(StudioColor.hex(of: try #require(view["color.ink"]?.slots[.dark]?.value)) == "#F5F9F9")
}

@Test func aColorEditChangesOnlyItsMode() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setColor("color.pattern", mode: .dark, hex: "#335c62")
    let compiled = try draft.sources.compile()
    #expect(compiled.tokens[.dark]?.color("color.pattern") != compiled.tokens[.light]?.color("color.pattern"))
    #expect(StudioColor.hex(of: try #require(draft.studioTokens["color.pattern"]?.slots[.dark]?.value)) == "#335C62")
    #expect(StudioColor.hex(of: try #require(draft.studioTokens["color.pattern"]?.slots[.light]?.value)) == "#C6D3D5")
    try draft.undo()
    #expect(draft.sources == (try Petrol.sources()))
}

@Test func scaleEditsKeepUnitsAndRefuseNonsense() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setDimension("space.paragraph", mode: .light, value: 10)
    try draft.setFontSize("font.heading.1", mode: .dark, value: 28)
    try draft.setLineHeight("font.body", mode: .light, value: 1.6)
    let compiled = try draft.sources.compile()
    #expect(compiled.tokens[.dark]?.dimension("space.paragraph") == 10, "a shared token changes in both modes")
    #expect(draft.studioTokens["space.paragraph"]?.slots[.light]?.value["unit"]?.stringValue == "px")
    #expect(throws: StudioEditError.invalidValue("-1.0")) { try draft.setDimension("space.paragraph", mode: .light, value: -1) }
    #expect(throws: StudioEditError.notAColor("space.paragraph")) { try draft.setColor("space.paragraph", mode: .light, hex: "#000") }
    #expect(throws: StudioEditError.invalidHex("#12")) { try draft.setColor("color.ink", mode: .light, hex: "#12") }
}

@Test func contrastMatchesWCAG() throws {
    #expect(abs(try #require(StudioColor.contrast("#000000", "#FFFFFF")) - 21) < 0.001)
    #expect(try #require(StudioColor.contrast("#0B3C44", "#F5F9F9")) > 4.5)
}

@Test func everyStudioSharesOneUndoAndRedoHistory() throws {
    let original = try Petrol.sources()
    var draft = StyleProjectDraft(sources: original)
    try draft.setColor("color.pattern", mode: .dark, hex: "#335c62")          // Color Studio
    let afterColor = draft.sources
    try draft.setDimension("space.paragraph", mode: .light, value: 10)         // Scale Studio
    let afterScale = draft.sources
    try draft.setTilePlacement("surface.header", TilePlacement(phaseX: 0.25))  // Surface Studio
    let afterSurface = draft.sources

    try draft.undo()
    try draft.undo()
    #expect(draft.sources == afterColor && draft.canRedo)
    try draft.redo()
    #expect(draft.sources == afterScale)
    try draft.redo()
    #expect(draft.sources == afterSurface && !draft.canRedo)
    #expect(throws: StyleProjectError.nothingToRedo) { try draft.redo() }

    // A new edit after an undo drops what could be redone.
    try draft.undo()
    try draft.setFontSize("font.heading.1", mode: .dark, value: 28)
    #expect(!draft.canRedo)

    // A refused edit records nothing: undo then takes back the last real edit.
    let before = draft.sources
    #expect(throws: StudioEditError.self) { try draft.setDimension("space.paragraph", mode: .light, value: -1) }
    #expect(throws: (any Error).self) { try draft.setTile("surface.header", pattern: "no-such-tile") }
    #expect(draft.sources == before)
    try draft.undo()
    #expect(draft.sources == afterScale)
    try draft.undo()
    try draft.undo()
    #expect(draft.sources == original && !draft.hasChanges && draft.canRedo)
}

@Test func theScaleStudioListsEveryFoundationDimensionFromDTCG() throws {
    // Radius, stroke and marker steps are not StyleTheme scale kinds; the studio reads them from DTCG.
    let document = try DTCGResolver.foundation().document
    let sources = StyleProjectSources(resolver: document, resources: .object([:]), styles: .object([:]))
    let scale = StudioTokens(sources).scale.map(\.id)
    #expect(scale.filter { $0.hasPrefix("dimension.") }.count == 37)
    #expect(scale.contains("dimension.radius.m") && scale.contains("dimension.space.none") && scale.contains("typography.code"))
    #expect(StudioTokens(sources)["dimension.stroke.2xs"]?.slots[.light]?.value["value"]?.numberValue == 0.5)
}
