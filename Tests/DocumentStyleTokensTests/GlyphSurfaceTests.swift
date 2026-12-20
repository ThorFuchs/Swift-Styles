// SPDX-License-Identifier: Apache-2.0
// Glyph fill with synthetic outlines: one fill over the line, clip with the winding rule, stroke last, text kept.
import ColorKit
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Paint
import Testing

private func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [GlyphPathCommand] {
    [.move(x: x0, y: y0), .line(x: x1, y: y0), .line(x: x1, y: y1), .line(x: x0, y: y1), .close]
}

private func line(winding: GlyphLine.WindingRule = .nonZero) -> GlyphLine {
    // "O O": an outer and an inner contour, a space with advance only, then the second O.
    let o = box(50, 0, 450, 700) + box(150, 100, 350, 600)
    return GlyphLine(text: "O O", unitsPerEm: 1000, ascender: 800, descender: -200, glyphs: [
        GlyphLineGlyph(glyphID: 50, cluster: 0, xAdvance: 500, path: o),
        GlyphLineGlyph(glyphID: 3, cluster: 1, xAdvance: 250, path: []),
        GlyphLineGlyph(glyphID: 50, cluster: 2, xAdvance: 500, path: o),
    ], winding: winding)
}

private func fill() throws -> (TilePattern, TileFill) {
    let catalog = try TileCatalog.bundled()
    let pattern = try #require(catalog.patterns.first { $0.channels.count == 2 })
    var colors: [TileChannel: Color] = [:]
    for (i, channel) in pattern.channels.enumerated() { colors[channel] = i == 0 ? .srgb(1, 1, 1) : .srgb(0, 0.3, 0.3) }
    return (pattern, TileFill(pattern: pattern.id, colors: colors, cellWidth: 8))
}

@Test func oneFillCoversTheLineAndTheStrokeComesLast() throws {
    let (pattern, tile) = try fill()
    let out = try GlyphSurface.svg(line(), sizePx: 40, pattern: pattern, fill: tile, stroke: ("#003333", 1))
    #expect(out.svg.components(separatedBy: "url(#line-fill)").count == 2, "a single fill for all glyphs")
    let fillAt = try #require(out.svg.range(of: "fill=\"url(#line-fill)\""))
    let strokeAt = try #require(out.svg.range(of: "stroke=\"#003333\""))
    #expect(fillAt.lowerBound < strokeAt.lowerBound)
    #expect(out.svg.contains("clip-rule=\"nonzero\""))
    #expect(out.svg.contains("xml:space=\"preserve\">O O</text>"))
    #expect(out.svg.contains("aria-label=\"O O\""))
}

@Test func spacesAdvanceWithoutContoursAndInnerContoursSurvive() throws {
    let (pattern, tile) = try fill()
    let out = try GlyphSurface.svg(line(winding: .evenOdd), sizePx: 40, pattern: pattern, fill: tile)
    #expect(out.glyphs.map(\.cluster) == [0, 1, 2])
    #expect(out.glyphs.map(\.closedContours) == [2, 0, 2])
    #expect(out.glyphs[2].x - out.glyphs[1].x == 10, "the space advances 250 units at 40 px")
    #expect(out.svg.contains("clip-rule=\"evenodd\""))
    #expect(!out.svg.contains("stroke="))
}

@Test func textIsEscapedAndBadSizesAreRefused() throws {
    let (pattern, tile) = try fill()
    var tricky = line()
    tricky.text = "<a&b>"
    let out = try GlyphSurface.svg(tricky, sizePx: 20, pattern: pattern, fill: tile)
    #expect(out.svg.contains("&lt;a&amp;b&gt;</text>"))
    #expect(throws: GlyphSurfaceError.invalidSize) { try GlyphSurface.svg(line(), sizePx: 0, pattern: pattern, fill: tile) }
}
