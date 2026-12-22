// SPDX-License-Identifier: Apache-2.0
// Shapes "B O office" in Source Sans 3 Regular from the Swift-Fonts catalog, fills the line with the
// Petrol header surface and checks what the glyph fill must keep.
//
// Usage: glyph-line <Examples/Petrol> <output-dir>
import DocumentStyleTokens
import DocumentStyles
import Foundation
import Typography

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: glyph-line <petrol-dir> <output-dir>\n".utf8))
    exit(2)
}
let petrol = URL(fileURLWithPath: arguments[0])
let output = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: String = "") {
    print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    if !ok { failures += 1 }
}

let text = "B O office"
let face = try FaceResolver.bundled().outlineFace(FaceRequest(.selector("sans.source"), weight: 400, size: 16))
let run = try face.shape(text, script: .latin)
let outlines = try face.outlines(glyphs: run.glyphs.map(\.glyphID))
print("face \(face.familyName ?? "?") \(face.styleName ?? "?") \(face.face.faceID) sha256 \(face.face.sha256.prefix(12)) "
      + "upem \(face.metrics.unitsPerEm) backend \(run.backend)")

@MainActor func commands(_ path: [GlyphPathElement]) -> [GlyphPathCommand] {
    path.map {
        switch $0 {
        case .move(let p): .move(x: p.x, y: p.y)
        case .line(let p): .line(x: p.x, y: p.y)
        case .quadratic(let c, let e): .quad(cx: c.x, cy: c.y, x: e.x, y: e.y)
        case .cubic(let c1, let c2, let e): .cubic(c1x: c1.x, c1y: c1.y, c2x: c2.x, c2y: c2.y, x: e.x, y: e.y)
        case .close: .close
        }
    }
}

// TrueType outlines fill by the nonzero rule.
let line = GlyphLine(
    text: text, unitsPerEm: Double(face.metrics.unitsPerEm), ascender: face.metrics.ascender,
    descender: face.metrics.descender,
    glyphs: zip(run.glyphs, outlines).map { glyph, outline in
        GlyphLineGlyph(glyphID: glyph.glyphID, cluster: glyph.cluster, xAdvance: glyph.xAdvance, yAdvance: glyph.yAdvance,
                       xOffset: glyph.xOffset, yOffset: glyph.yOffset, path: commands(outline.path))
    },
    winding: .nonZero)

let sources = try StyleProjectSources(
    resolver: Data(contentsOf: petrol.appendingPathComponent("petrol.resolver.json")),
    resources: Data(contentsOf: petrol.appendingPathComponent("petrol.resources.json")),
    styles: Data(contentsOf: petrol.appendingPathComponent("petrol.styles.json")))
let compiled = try sources.compile()
guard let tile = compiled.tiles.first else { fatalError("Petrol binds no tile surface") }

for mode in ThemeMode.allCases {
    guard let fill = tile.fills[mode] else { continue }
    let ink = compiled.resolved.mode(mode).ink.hex
    let out = try GlyphSurface.svg(line, sizePx: 200, pattern: tile.pattern, fill: fill, stroke: (ink, 1.5), padding: 8)
    try Data(out.svg.utf8).write(to: output.appendingPathComponent("b-o-office-\(mode.rawValue.lowercased()).svg"))
    if mode == .light {
        let clusters = out.glyphs.map(\.cluster)
        check(clusters == [0, 1, 2, 3, 4, 5, 7, 8, 9], "UTF-8 clusters with the ff ligature", "\(clusters)")
        check(out.glyphs.count == 9, "nine glyphs for ten characters", "\(out.glyphs.count)")
        let contours = out.glyphs.map(\.closedContours)
        check(contours[0] == 3, "B keeps both counters (3 contours)", "\(contours[0])")
        check(contours[2] == 2, "O keeps its inner contour (2 contours)", "\(contours[2])")
        check(contours[1] == 0 && out.glyphs[1].advance > 0, "the space advances without a contour",
              "contours \(contours[1]), advance \(out.glyphs[1].advance)")
        check(out.svg.components(separatedBy: "url(#line-fill)").count == 2, "one fill for the whole line")
        let fillAt = out.svg.range(of: "fill=\"url(#line-fill)\"")?.lowerBound
        let strokeAt = out.svg.range(of: "stroke=\"\(ink)\"")?.lowerBound
        check(fillAt != nil && strokeAt != nil && fillAt! < strokeAt!, "the stroke is drawn after the fill")
        check(out.svg.contains(">B O office</text>"), "the text stays selectable in the SVG")
        let pens = out.glyphs.map(\.x)
        check(zip(pens, pens.dropFirst()).allSatisfy { $0 < $1 }, "glyph positions advance left to right")
    }
}
print(failures == 0 ? "all glyph checks passed" : "\(failures) glyph checks failed")
exit(failures == 0 ? 0 : 1)
