// SPDX-License-Identifier: Apache-2.0
// Palettes, harmonies, gradients and meshes: what the studios write, take back and refuse.
import ColorKit
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Paint
import Testing

private let petrol = "#0F666E"

private func draft(_ sources: StyleProjectSources) -> StyleProjectDraft { StyleProjectDraft(sources: sources) }

/// Equal up to one of 255 steps per channel: a color in the middle of two may round either way.
private func near(_ a: String?, _ b: String) -> Bool {
    guard let x = a.flatMap(StudioColor.components), let y = StudioColor.components(b) else { return false }
    return zip(x, y).allSatisfy { abs($0 - $1) < 1.01 / 255 }
}

/// Petrol lists no resources of its own; a style file does.
private func bothKinds() throws -> [StyleProjectSources] {
    [try Petrol.sources(), try StyleProjectSources(theme: BuiltinThemes.all[0])]
}

@Test(arguments: ColorHarmony.allCases)
func everyHarmonyGivesDistinctColorsInBothModes(_ harmony: ColorHarmony) throws {
    for count in ColorHarmony.counts {
        let swatches = try harmony.swatches(base: petrol, count: count)
        #expect(swatches.count == count)
        #expect(swatches[0].light == petrol, "the base color comes first and unchanged")
        #expect(Set(swatches.map(\.light)).count == count && Set(swatches.map(\.dark)).count == count, "\(harmony) \(count)")
        #expect(try harmony.swatches(base: petrol, count: count) == swatches)
    }
}

@Test func harmoniesTurnTheHueThatSwiftColorTurns() throws {
    let color = ColorKit.Color(hex: petrol)
    let base = try #require(color)
    let expected = try ColorGeneration.triadic(base).map { StudioColor.hex($0.mapped(into: .srgb, using: .reduceChroma).components(in: .srgb)) }
    #expect(try ColorHarmony.triadic.swatches(base: petrol, count: 3).map(\.light) == expected)
}

@Test func aGrayHasNoHarmonyButShades() throws {
    #expect(throws: ColorGenerationError.powerlessHue) { try ColorHarmony.triadic.swatches(base: "#808080", count: 3) }
    #expect(try ColorHarmony.monochromatic.swatches(base: "#808080", count: 5).count == 5)
    #expect(throws: ColorGenerationError.invalidCount(17)) { try ColorHarmony.triadic.swatches(base: petrol, count: 17) }
    #expect(throws: StudioEditError.invalidHex("petrol")) { try ColorHarmony.triadic.swatches(base: "petrol", count: 3) }
    for edge in ["#000000", "#FFFFFF"] {
        #expect(try ColorHarmony.monochromatic.swatches(base: edge, count: 4).allSatisfy { StudioColor.components($0.dark) != nil })
    }
}

@Test func findingsNameContrastAndRepeats() {
    let page = StudioSwatch(light: "#FFFFFF", dark: "#101010")
    let found = PaletteFinding.check(
        [StudioSwatch(light: "#0F666E", dark: "#80C0C8"), StudioSwatch(light: "#F0F0F0", dark: "#80c0c8")], page: page)
    #expect(found.count == 2)
    #expect(found.contains(.repeated(index: 1, of: 0, mode: .dark)))
    #expect(found.contains { if case .lowContrast(1, .light, _) = $0 { true } else { false } })
}

@Test func everyBundledPaletteFitsAStyle() throws {
    let catalog = try ColorCatalog.bundled()
    for palette in try PaletteCatalog.bundled().palettes {
        let swatches = try palette.swatches(in: catalog)
        #expect(swatches.count == palette.members.count)
        var draft = draft(try Petrol.sources())
        let id = try draft.addPalette(palette.title, swatches)
        try draft.setRoleProperty(.palette, for: .diagram, to: .value(id))
        let theme = try draft.sources.compile().theme
        #expect(theme.palettes.first?.light == swatches.map(\.light), "\(palette.id)")
    }
}

@Test func aPaletteReachesTheThemeAndSurvivesTheFile() throws {
    for sources in try bothKinds() {
        var draft = draft(sources)
        let swatches = try ColorHarmony.triadic.swatches(base: petrol, count: 6)
        let id = try draft.addPalette("Series Größe", swatches)
        #expect(id == "palette.series-grosse" || id == "palette.series-gro-e")
        #expect(draft.paletteStudio.palette(id)?.swatches == swatches)
        let second = try draft.addPalette("Series Größe", swatches)
        #expect(second == "\(id)-2", "a taken name gets a number")
        try draft.undo()
        try draft.setRoleProperty(.palette, for: .diagram, to: .value(id))
        let compiled = try draft.sources.compile()
        let palette = try #require(compiled.theme.palettes.first { $0.label == "Series Größe" })
        #expect(palette.light == swatches.map(\.light) && palette.dark == swatches.map(\.dark))
        let reopened = try StyleDocument.open(StyleDocument(name: "Test", sources: draft.sources).data())
        #expect(PaletteStudio(reopened.sources).palette(id)?.swatches == swatches)
        try draft.undo()
        try draft.undo()
        #expect(draft.sources == sources, "adding a palette is one undo step")
    }
}

@Test func paletteEditsKeepTheNameAndDropOnlyTheirOwnTokens() throws {
    for sources in try bothKinds() {
        var draft = draft(sources)
        let id = try draft.addPalette("Series", ColorHarmony.triadic.swatches(base: petrol, count: 3))
        try draft.addPaletteColor(id, token: "color.ink")
        try draft.addPaletteColor(id, StudioSwatch(name: "Warm", light: "#b96b3a", dark: "#d99b6a"))
        #expect(draft.paletteStudio.palette(id)?.colors.last?.swatch == StudioSwatch(name: "Warm", light: "#B96B3A", dark: "#D99B6A"))
        try draft.movePaletteColor(id, from: 4, to: 0)
        #expect(draft.paletteStudio.palette(id)?.colors.map(\.token.description)
                == ["\(id).4", "\(id).1", "\(id).2", "\(id).3", "color.ink"])
        try draft.setPaletteLabel(id, " Chart ")
        #expect(draft.paletteStudio.palette(id)?.label == "Chart")
        // A token something else uses stays.
        try draft.setPaperColor(TokenPath("\(id).1"))
        try draft.replacePalette(id, [StudioSwatch(light: "#111111", dark: "#EEEEEE"), StudioSwatch(light: "#222222", dark: "#DDDDDD")])
        let tokens = Set(draft.studioTokens.colors.map(\.id).filter { $0.hasPrefix(id) })
        #expect(tokens.contains("\(id).1") && tokens.count == 3)
        #expect(draft.studioTokens["color.ink"] != nil)
        #expect(throws: StudioEditError.paletteSize(1)) { try draft.removePaletteColor(id, at: 0) }
        // In use: refused. Unused: gone with its tokens.
        try draft.setPaperColor("color.paper")
        try draft.setRoleProperty(.palette, for: .diagram, to: .value(id))
        #expect(throws: StudioEditError.self) { try draft.removePalette(id) }
        try draft.setRoleProperty(.palette, for: .diagram, to: .inherit)
        try draft.removePalette(id)
        #expect(draft.paletteStudio.palette(id) == nil)
        #expect(!draft.studioTokens.colors.contains { $0.id == "\(id).2" })
        _ = try draft.sources.compile()
    }
}

@Test func eachColorOfAPaletteIsEditedPerMode() throws {
    var draft = draft(try Petrol.sources())
    let id = try draft.addPalette("Same", [StudioSwatch(light: "#111111", dark: "#111111"), StudioSwatch(light: "#222222", dark: "#222222")])
    try draft.setColor(TokenPath("\(id).1"), mode: .dark, hex: "#EEEEEE")
    #expect(draft.paletteStudio.palette(id)?.swatches.first == StudioSwatch(light: "#111111", dark: "#EEEEEE"))
}

@Test func aThemeHoldsEightPalettes() throws {
    var draft = draft(try Petrol.sources())
    let two = [StudioSwatch(light: "#111111", dark: "#EEEEEE"), StudioSwatch(light: "#222222", dark: "#DDDDDD")]
    for number in 1...8 { try draft.addPalette("P\(number)", two) }
    let before = draft.sources
    #expect(throws: StudioEditError.tooMany("palettes", limit: 8)) { try draft.addPalette("P9", two) }
    #expect(throws: StudioEditError.invalidName("  ")) { try draft.addFill("  ", start: two[0]) }
    #expect(throws: StudioEditError.invalidHex("#12")) { try draft.addFill("Bad", start: StudioSwatch(light: "#12", dark: "#000000")) }
    #expect(draft.sources == before, "a refused edit changes nothing")
}

@Test func aGradientReachesTheTargets() throws {
    for sources in try bothKinds() {
        var draft = draft(sources)
        let start = StudioSwatch(light: "#E0F0F0", dark: "#103038"), end = StudioSwatch(light: "#F0E0D0", dark: "#382010")
        let id = try draft.addFill("Header", start: start)
        try draft.setRoleProperty(.surface, for: .quote, to: .value(id))
        #expect(try !draft.sources.compile().css(mode: .light).source.contains("linear-gradient(90deg, #E0F0F0"))
        try draft.setFillEnd(id, end)
        #expect(try draft.sources.compile().css(mode: .light).source.contains("linear-gradient(90deg, #E0F0F0 0%, #F0E0D0 100%)"))
        #expect(try draft.sources.compile().css(mode: .dark).source.contains("linear-gradient(90deg, #103038 0%, #382010 100%)"))
        try draft.reverseFill(id)
        #expect(draft.paletteStudio.fill(id)?.start.swatch == end)
        try draft.setFillEnd(id, nil)
        #expect(draft.paletteStudio.fill(id)?.end == nil)
        #expect(!draft.studioTokens.colors.contains { $0.id == "\(id).start" }, "the color that is gone leaves no token")
        try draft.replaceFill(id, start: start, end: end)
        try draft.setFillLabel(id, "Top")
        #expect(draft.paletteStudio.fill(id).map { [$0.label, $0.start.swatch?.light, $0.end?.swatch?.light] } == ["Top", "#E0F0F0", "#F0E0D0"])
        #expect(throws: StudioEditError.self) { try draft.removeFill(id) }
        try draft.setRoleProperty(.surface, for: .quote, to: .inherit)
        try draft.removeFill(id)
        #expect(!draft.studioTokens.colors.contains { $0.id.hasPrefix(id + ".") })
        _ = try draft.sources.compile()
    }
}

@Test func gradientsFromSwiftColorOpenInTheEditor() throws {
    let presets = try PaintPresets.bundled().gradients
    let opened = presets.compactMap { preset in StudioGradient(preset).map { (preset, $0) } }
    #expect(presets.count - opened.count == 1, "only the angular preset has no counterpart")
    for (preset, gradient) in opened {
        #expect(try gradient.validated() == gradient)
        if case .linear(let start, let end) = preset.geometry {
            let line = gradient.line
            for (a, b) in [(line.start, start), (line.end, end)] { #expect(abs(a.x - b.x) + abs(a.y - b.y) < 1e-9) }
        }
        for position in [0, 0.3, 0.8, 1] {
            let rgb = preset.sample(at: position)
            #expect(near(gradient.color(at: position), StudioColor.hex([rgb.red, rgb.green, rgb.blue])), "\(preset.id) \(position)")
        }
    }
}

@Test func gradientStopsKeepTheirOrder() throws {
    var gradient = StudioGradient(colors: ["#000000", "#FFFFFF"])
    let added = gradient.insertStop()
    #expect(added == 1)
    #expect(gradient.stops[1].position == 0.5 && near(gradient.stops[1].color, "#808080"))
    gradient.moveStop(at: 1, to: 4)
    #expect(gradient.stops[1].position == 0.99)
    gradient.moveStop(at: 0, to: 0.5)
    #expect(gradient.stops[0].position == 0, "the ends stay")
    gradient.reverse()
    #expect(gradient.stops.first?.color == "#FFFFFF" && gradient.stops.last?.color == "#000000")
    #expect(try gradient.validated() == gradient)
    gradient.removeStop(at: 0)
    #expect(gradient.stops.count == 3)
    gradient.removeStop(at: 1)
    while gradient.insertStop() != nil {}
    #expect(gradient.stops.count == 6)
    #expect(throws: StudioGradient.Invalid.stopCount(1)) { try StudioGradient(colors: ["#000000"]).validated() }
    #expect(throws: StudioGradient.Invalid.positions) {
        try StudioGradient(stops: [.init(position: 0, color: "#000"), .init(position: 0.5, color: "#FFF")]).validated()
    }
    #expect(throws: StudioGradient.Invalid.color("red")) { try StudioGradient(colors: ["red", "#000000"]).validated() }
    // The middle is worse than both ends.
    let middle = StudioGradient(colors: ["#FFFFFF", "#767676", "#FFFFFF"])
    #expect(try #require(middle.contrast(with: "#000000")) < 5)
}

@Test func presetsAreReadOnce() throws {
    let presets = try #require(ColorPresets.bundled)
    #expect(presets.palettes.count == 10 && presets.gradients.count == 11 && presets.meshes.count == 4)
    #expect(presets.palettes[0].title == "Categorical · Editorial")
    for mesh in presets.meshes { #expect(try presets.mesh(mesh.id, page: "#FFFFFF").points.count == 9) }
    #expect(try presets.mesh(seed: 3, palette: "categorical.muted", page: "#FFFFFF").background == "#FFFFFF")
}

@Test func meshPointsStayOnTheirEdgesAndNeverFold() throws {
    var mesh = try #require(StudioMesh(colors: ["#0F666E", "#F5F9F9"]))
    #expect(try mesh.validated() == mesh)
    let corner = mesh.movePoint(0, x: 0.2, y: 0.2)
    #expect(!corner, "corners are fixed")
    let edge = mesh.movePoint(1, x: 0.6, y: 0.4)
    #expect(edge)
    #expect(mesh.points[1].x == 0.6 && mesh.points[1].y == 0)
    let center = mesh.movePoint(4, x: 0.4, y: 0.55)
    #expect(center)
    let before = mesh
    let folded = mesh.movePoint(4, x: 0.99, y: 0.5)
    #expect(!folded && mesh == before, "a move that folds the mesh changes nothing")
    mesh.resetPositions()
    #expect(mesh == StudioMesh(colors: ["#0F666E", "#F5F9F9"]))
    mesh.points[4].x = 0.95
    #expect(throws: StudioMesh.Invalid.folded) { try mesh.validated() }
    #expect(try JSONDecoder().decode(StudioMesh.self, from: JSONEncoder().encode(before)) == before)
}

@Test func meshesFromSwiftColorOpenInTheEditor() throws {
    let presets = try PaintPresets.bundled(), catalog = try ColorCatalog.bundled()
    for preset in presets.meshes {
        let mesh = try StudioMesh(preset: preset, page: "#F5F9F9", catalog: catalog)
        #expect(try mesh.background == "#F5F9F9" && mesh.validated() == mesh)
    }
    let palette = try PaletteCatalog.bundled().palette("categorical.muted")
    let first = try StudioMesh(seed: 7, palette: palette, page: "#FFFFFF", presets: presets, catalog: catalog)
    #expect(try StudioMesh(seed: 7, palette: palette, page: "#FFFFFF", presets: presets, catalog: catalog) == first)
    let other = try StudioMesh(seed: 8, palette: palette, page: "#FFFFFF", presets: presets, catalog: catalog)
    #expect(other != first)
    #expect(near(StudioMesh(StudioGradient(colors: ["#000000", "#FFFFFF"]))?.points[4].color, "#808080"))
}
