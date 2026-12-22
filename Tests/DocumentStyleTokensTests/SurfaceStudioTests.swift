// SPDX-License-Identifier: Apache-2.0
// Surface Studio on the Petrol example: the catalog by family, channel gaps after a pattern switch,
// placement edits with undo, rotation in each target and the offset conversion for Rhoe imports.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Paint
import Testing

private func errors(_ sources: StyleProjectSources) -> [StyleDiagnostic] {
    do {
        _ = try sources.compile()
        return []
    } catch StyleCompileError.failed(let diagnostics) {
        return diagnostics.filter { $0.severity == .error }
    } catch {
        return [StyleDiagnostic(.error, "\(error)", subject: "", "")]
    }
}

/// A color token for each channel name in the Petrol resolver.
private let channelTokens: [String: TokenPath] = [
    "background": "color.paper", "primary": "color.pattern", "secondary": "color.ink", "tertiary": "color.ink",
]

@Test func surfaceStudioListsTheCatalogByFamily() throws {
    let studio = try SurfaceStudio()
    let families = studio.families
    #expect(families.count == 14)
    #expect(families.reduce(0) { $0 + $1.patterns.count } == 58)
    #expect(Set(families.flatMap { $0.patterns.map(\.id) }).count == 58)
    #expect(families.allSatisfy { family in family.patterns.allSatisfy { $0.family == family.name } })
}

@Test func everyMissingChannelIsNamedOnce() throws {
    let studio = try SurfaceStudio()
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    var omitted = 0
    for pattern in studio.catalog.patterns {
        try draft.setTile("surface.header", pattern: pattern.id)
        for channel in SurfaceStudio.channelNames {
            try draft.setTileChannel("surface.header", channel: channel,
                                     token: SurfaceStudio.required(pattern).contains(channel) ? channelTokens[channel] : nil)
        }
        #expect(errors(draft.sources).isEmpty, "\(pattern.id) with every channel bound")
        for channel in SurfaceStudio.required(pattern) {
            var gap = draft
            try gap.setTileChannel("surface.header", channel: channel, token: nil)
            #expect(try studio.binding("surface.header", in: gap.sources).missing == [channel])
            let found = errors(gap.sources)
            #expect(found.count == 1 && found[0].code == "tile-channel-missing"
                    && found[0].detail.hasSuffix("needs channel \(channel)"), "\(pattern.id) without \(channel)")
            omitted += 1
        }
    }
    #expect(omitted == 169)
}

@Test func aPatternSwitchShowsTheGapAndKeepsUnusedChannels() throws {
    let studio = try SurfaceStudio()
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTile("surface.header", pattern: "stripes.pinstripe")
    let switched = try studio.binding("surface.header", in: draft.sources)
    #expect(switched.missing == ["secondary"])
    #expect(switched.channels.first { $0.name == "primary" }?.state == .bound)

    try draft.setTileChannel("surface.header", channel: "secondary", token: "color.ink")
    #expect(errors(draft.sources).isEmpty)

    // Back to dots.fine: the secondary binding stays and is reported as unused.
    try draft.setTile("surface.header", pattern: "TIL-0001")
    let back = try studio.binding("surface.header", in: draft.sources)
    #expect(back.missing.isEmpty)
    #expect(back.channels.first { $0.name == "secondary" }?.state == .unused)
    #expect(try draft.sources.compile().diagnostics.contains { $0.code == "tile-channel-unused" })

    try draft.undo()
    try draft.undo()
    try draft.undo()
    #expect(draft.sources == (try Petrol.sources()))
}

@Test func rotationIsDrawnInCSSAndTakesTheFallbackInTypst() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTilePlacement("surface.header", TilePlacement(anchorX: 3, anchorY: 4, rotation: 30))
    let compiled = try draft.sources.compile()

    let css = try compiled.css(mode: .light).source
    let header = css.split(separator: "\n").first { $0.contains("thead tr { background-image") }.map(String.init) ?? ""
    #expect(header.contains("background-size: 100% 100%") && header.contains("no-repeat"))
    #expect(header.contains("patternTransform=%22translate(3 4) rotate(30)%22"))
    #expect(compiled.exportFindings(target: "css").isEmpty)
    #expect(!(try compiled.css(mode: .light)).diagnostics.contains { $0.code.hasPrefix("tile-") })

    let typst = try compiled.typst(availableFamilies: ["Source Sans 3"])
    #expect(!typst.style.source.contains("header-row: tiling"))
    #expect(!typst.style.source.contains("set table(fill:"))
    #expect(typst.style.diagnostics.contains { $0.code == "tile-fallback-used" && $0.detail.contains("axis-aligned") })
    #expect(compiled.exportFindings(target: "typst").isEmpty, "the Petrol profile allows the fallback")

    // A required tile refuses strict Typst export.
    var required = draft.sources
    try required.resources.set(["paints", "surface.header", "required"], to: .bool(true))
    #expect(try required.compile().exportFindings(target: "typst").map(\.code) == ["tile-required-unsupported"])

    // A full turn is no rotation, and a reset removes the placement from the file.
    try draft.setTilePlacement("surface.header", TilePlacement(rotation: 360))
    #expect(try draft.sources.compile().typst(availableFamilies: []).style.source.contains("header-row: tiling"))
    try draft.setTilePlacement("surface.header", TilePlacement())
    #expect(draft.sources == (try Petrol.sources()))
}

@Test func anAxisAlignedPlacementKeepsTheRepeatingCell() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTilePlacement("surface.header", TilePlacement(anchorX: 2, phaseX: 0.25))
    let compiled = try draft.sources.compile()
    let fill = try #require(compiled.tiles.first?.fills[.light])
    #expect(fill.anchorX == 2 && fill.phaseX == 0.25 && fill.rotation == 0)
    let header = try compiled.css(mode: .light).source.split(separator: "\n").first { $0.contains("thead tr { background-image") } ?? ""
    #expect(header.contains("background-size: 12px 12px"))
    #expect(String(header).removingPercentEncoding?.contains("translate(5 0)") == true)  // 2 + 0.25 × 12
    #expect(try compiled.typst(availableFamilies: []).style.source.contains("header-row: tiling"))
    #expect(compiled.paintCanonicalText(mode: .light).contains("anchor=2.0,0.0 phase=0.25,0.0"))
}

@Test func rhoeOffsetsBecomeAPaintOrigin() throws {
    // The donor reads the cell at B⁻¹(x − A) + φ. Paint with origin T and phase zero reads it at
    // B⁻¹(x − T). Both must agree up to whole cells at every point.
    let cases: [(w: Double, h: Double, deg: Double, ax: Double, ay: Double, px: Double, py: Double)] = [
        (16, 16, 0, 0, 0, 0.25, 0), (19, 12, 23, 0, 0, 0.25, 0), (19, 12, 23, 5, -3, -0.4, 1.7),
        (10, 30, -71, 2.5, 8, 3.25, -0.125), (12, 12, 90, 0, 0, 0.5, 0.5),
    ]
    for c in cases {
        let placement = try TilePlacement.fromRhoe(
            anchorX: c.ax, anchorY: c.ay, phaseX: c.px, phaseY: c.py, cellWidth: c.w, cellHeight: c.h, rotation: c.deg)
        #expect(placement.phaseX == 0 && placement.phaseY == 0 && placement.rotation == c.deg)
        let t = c.deg * .pi / 180
        func cell(_ x: Double, _ y: Double, ox: Double, oy: Double) -> (Double, Double) {
            let dx = x - ox, dy = y - oy
            return ((cos(t) * dx + sin(t) * dy) / c.w, (-sin(t) * dx + cos(t) * dy) / c.h)
        }
        for (x, y) in [(0.0, 0.0), (7.3, -2.1), (100, 41), (-55.5, 12.25)] {
            let donor = cell(x, y, ox: c.ax, oy: c.ay)
            let paint = cell(x, y, ox: placement.anchorX, oy: placement.anchorY)
            let du = donor.0 + c.px - paint.0, dv = donor.1 + c.py - paint.1
            #expect(abs(du - du.rounded()) < 1e-9 && abs(dv - dv.rounded()) < 1e-9, "\(c) at \(x), \(y)")
        }
    }
    #expect(throws: TilePlacement.Invalid.notFinite("phaseX")) {
        try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: .nan, phaseY: 0, cellWidth: 1, cellHeight: 1, rotation: 0)
    }
    #expect(throws: TilePlacement.Invalid.invalidCell) {
        try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: 0, phaseY: 0, cellWidth: 0, cellHeight: 1, rotation: 0)
    }
}

@Test func rectangularCellsReachEveryTarget() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTileCell("surface.header", width: "pattern.cell", height: "space.paragraph")
    let compiled = try draft.sources.compile()
    let fill = try #require(compiled.tiles.first?.fills[.light])
    #expect(fill.cellWidth == 12 && fill.cellHeight == 8)
    #expect(try compiled.css(mode: .light).source.contains("background-size: 12px 8px"))
    #expect(try compiled.typst(availableFamilies: []).style.source.contains("tiling(size: (9pt, 6pt)"))
    #expect(compiled.paintCanonicalText(mode: .light).contains("cell=12.0x8.0"))
    try draft.setTileCell("surface.header", width: "pattern.cell", height: nil)
    try draft.undo()
    try draft.undo()
    #expect(draft.sources == (try Petrol.sources()))
}

@Test func negativePhaseIsTheSameLatticeOneCellOver() throws {
    var negative = StyleProjectDraft(sources: try Petrol.sources())
    try negative.setTilePlacement("surface.header", TilePlacement(phaseX: -0.25))
    var positive = StyleProjectDraft(sources: try Petrol.sources())
    try positive.setTilePlacement("surface.header", TilePlacement(anchorX: -12, phaseX: 0.75))
    let a = try #require(try negative.sources.compile().tiles.first?.fills[.light])
    let b = try #require(try positive.sources.compile().tiles.first?.fills[.light])
    // Paint's origin: anchor + frac(phase) × cell, with the sign of the phase.
    #expect(a.anchorX + a.phaseX.truncatingRemainder(dividingBy: 1) * 12 == b.anchorX + b.phaseX * 12)
    // The donor convention floors negative phases: −0.25 and 0.75 give the same origin.
    let fromNegative = try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: -0.25, phaseY: -1.5,
                                                  cellWidth: 12, cellHeight: 8, rotation: 23)
    let fromPositive = try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: 0.75, phaseY: 0.5,
                                                  cellWidth: 12, cellHeight: 8, rotation: 23)
    #expect(abs(fromNegative.anchorX - fromPositive.anchorX) < 1e-12 && abs(fromNegative.anchorY - fromPositive.anchorY) < 1e-12)
}

@Test func transparentChannelsAreRefused() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setToken("color.pattern", context: ("mode", "light"), value: .object([
        "colorSpace": .string("srgb"), "components": .array([0.5, 0.5, 0.5].map(JSONValue.number)), "alpha": .number(0.5),
    ]))
    #expect(errors(draft.sources).map(\.code) == ["tile-channel-alpha"])
}

@Test func aShearedOrMirroredBasisIsRefused() throws {
    let deg = 23.0 * .pi / 180
    let rotated = try TilePlacement.fromRhoe(
        anchorX: 5, anchorY: -3, phaseX: -0.4, phaseY: 1.7,
        basis: (19 * cos(deg), 19 * sin(deg)), (-12 * sin(deg), 12 * cos(deg)))
    let direct = try TilePlacement.fromRhoe(anchorX: 5, anchorY: -3, phaseX: -0.4, phaseY: 1.7,
                                            cellWidth: 19, cellHeight: 12, rotation: 23)
    #expect(abs(rotated.cellWidth - 19) < 1e-9 && abs(rotated.cellHeight - 12) < 1e-9)
    #expect(abs(rotated.placement.rotation - 23) < 1e-9 && abs(rotated.placement.anchorX - direct.anchorX) < 1e-9
            && abs(rotated.placement.anchorY - direct.anchorY) < 1e-9)
    // A plain Result instead of a typed `catch .shear`: Xcode's Swift 6.3 crashes on that pattern in SILGen.
    let sheared = Result { try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: 0, phaseY: 0, basis: (12, 0), (3, 12)) }
    switch sheared {
    case .failure(let error as TilePlacement.Invalid):
        if case .shear(let degrees) = error {
            #expect(abs(degrees - atan(3.0 / 12) * 180 / .pi) < 1e-9)
        } else {
            Issue.record("expected a shear, got \(error)")
        }
    default:
        Issue.record("a sheared basis was accepted")
    }
    #expect(throws: TilePlacement.Invalid.mirrored) {
        try TilePlacement.fromRhoe(anchorX: 0, anchorY: 0, phaseX: 0, phaseY: 0, basis: (12, 0), (0, -12))
    }
}
