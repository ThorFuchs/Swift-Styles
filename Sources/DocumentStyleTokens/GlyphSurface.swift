// SPDX-License-Identifier: Apache-2.0
// A tile filling the glyphs of one line of text. The font provider shapes the line and supplies the
// outlines; Paint supplies the surface. This file only places them: one fill with one origin across
// the whole line, masked by the glyph outlines with their winding rule, the outline stroke drawn last,
// and the text itself kept in the output so it stays selectable and editable. Nothing is parsed here.
import Foundation
import Paint

/// One outline command in font units, y up.
public enum GlyphPathCommand: Equatable, Sendable {
    case move(x: Double, y: Double)
    case line(x: Double, y: Double)
    case quad(cx: Double, cy: Double, x: Double, y: Double)
    case cubic(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)
    case close
}

/// One shaped glyph, as the shaping backend reports it, in font units.
public struct GlyphLineGlyph: Equatable, Sendable {
    public var glyphID: UInt16
    /// UTF-8 offset of the first character of the glyph's cluster in the line's text.
    public var cluster: Int
    public var xAdvance: Double
    public var yAdvance: Double
    public var xOffset: Double
    public var yOffset: Double
    public var path: [GlyphPathCommand]

    public init(glyphID: UInt16, cluster: Int, xAdvance: Double, yAdvance: Double = 0, xOffset: Double = 0,
                yOffset: Double = 0, path: [GlyphPathCommand]) {
        self.glyphID = glyphID
        self.cluster = cluster
        self.xAdvance = xAdvance
        self.yAdvance = yAdvance
        self.xOffset = xOffset
        self.yOffset = yOffset
        self.path = path
    }

    /// Closed contours: counters such as the two in `B` stay separate subpaths.
    public var closedContours: Int { path.filter { $0 == .close }.count }
}

/// A shaped line of one face.
public struct GlyphLine: Equatable, Sendable {
    public enum WindingRule: String, Equatable, Sendable {
        case nonZero = "nonzero"
        case evenOdd = "evenodd"
    }

    public var text: String
    public var unitsPerEm: Double
    public var ascender: Double
    public var descender: Double
    public var glyphs: [GlyphLineGlyph]
    /// TrueType and CFF outlines use non-zero winding; the rule travels with the outlines.
    public var winding: WindingRule

    public init(text: String, unitsPerEm: Double, ascender: Double, descender: Double, glyphs: [GlyphLineGlyph],
                winding: WindingRule = .nonZero) {
        self.text = text
        self.unitsPerEm = unitsPerEm
        self.ascender = ascender
        self.descender = descender
        self.glyphs = glyphs
        self.winding = winding
    }
}

public struct GlyphSurfaceOutput: Equatable, Sendable {
    public struct Placed: Equatable, Sendable {
        public var glyphID: UInt16
        public var cluster: Int
        /// Pen position and advance in CSS px.
        public var x: Double
        public var advance: Double
        public var closedContours: Int
    }

    public var svg: String
    public var width: Double
    public var height: Double
    public var baseline: Double
    public var glyphs: [Placed]
}

public enum GlyphSurfaceError: Error, Equatable, Sendable {
    case invalidSize
    case invalidLine(String)
    case paint(TileSVGError)
}

public enum GlyphSurface {
    /// The line as SVG at `sizePx`: the tile `fill` over the line box with its origin at the box's top
    /// left, clipped to the glyph outlines, then the outline `stroke` (CSS color and width in px), then
    /// the text as a transparent `<text>` element for selection, search and editing.
    public static func svg(_ line: GlyphLine, sizePx: Double, pattern: TilePattern, fill: TileFill,
                           stroke: (color: String, widthPx: Double)? = nil, padding: Double = 2)
        throws(GlyphSurfaceError) -> GlyphSurfaceOutput
    {
        guard sizePx.isFinite, sizePx > 0, padding.isFinite, padding >= 0 else { throw .invalidSize }
        guard line.unitsPerEm > 0, line.ascender > line.descender else { throw .invalidLine("metrics") }
        let scale = sizePx / line.unitsPerEm
        let baseline = padding + line.ascender * scale
        func n(_ v: Double) -> String {
            let r = (v * 1000).rounded() / 1000
            return r == r.rounded() ? String(Int(r)) : String(r)
        }
        var pen = 0.0
        var paths: [String] = []
        var placed: [GlyphSurfaceOutput.Placed] = []
        for glyph in line.glyphs {
            guard glyph.xAdvance.isFinite, glyph.xOffset.isFinite, glyph.yOffset.isFinite else {
                throw .invalidLine("glyph \(glyph.glyphID)")
            }
            let ox = padding + (pen + glyph.xOffset) * scale, oy = baseline - glyph.yOffset * scale
            func p(_ x: Double, _ y: Double) -> String { "\(n(ox + x * scale)) \(n(oy - y * scale))" }
            var d = ""
            for command in glyph.path {
                switch command {
                case let .move(x, y): d += "M\(p(x, y))"
                case let .line(x, y): d += "L\(p(x, y))"
                case let .quad(cx, cy, x, y): d += "Q\(p(cx, cy)) \(p(x, y))"
                case let .cubic(c1x, c1y, c2x, c2y, x, y): d += "C\(p(c1x, c1y)) \(p(c2x, c2y)) \(p(x, y))"
                case .close: d += "Z"
                }
            }
            if !d.isEmpty { paths.append(d) }
            placed.append(.init(glyphID: glyph.glyphID, cluster: glyph.cluster, x: padding + pen * scale,
                                advance: glyph.xAdvance * scale, closedContours: glyph.closedContours))
            pen += glyph.xAdvance
        }
        let width = 2 * padding + pen * scale
        let height = 2 * padding + (line.ascender - line.descender) * scale
        let patternSVG: String
        do { patternSVG = try pattern.svgPattern(id: "line-fill", fill: fill) } catch { throw .paint(error) }
        let outline = paths.joined(separator: " ")
        let rule = line.winding.rawValue
        var svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(width))\" height=\"\(n(height))\" "
            + "viewBox=\"0 0 \(n(width)) \(n(height))\" role=\"img\" aria-label=\"\(escaped(line.text))\">"
        svg += "<defs>\(patternSVG)<clipPath id=\"glyphs\" clipPathUnits=\"userSpaceOnUse\">"
            + "<path d=\"\(outline)\" clip-rule=\"\(rule)\"/></clipPath></defs>"
        // One fill for the whole line: every glyph shows the same lattice.
        svg += "<rect width=\"\(n(width))\" height=\"\(n(height))\" fill=\"url(#line-fill)\" clip-path=\"url(#glyphs)\"/>"
        if let stroke {
            svg += "<path d=\"\(outline)\" fill=\"none\" fill-rule=\"\(rule)\" stroke=\"\(escaped(stroke.color))\" "
                + "stroke-width=\"\(n(stroke.widthPx))\" stroke-linejoin=\"round\"/>"
        }
        svg += "<text x=\"\(n(padding))\" y=\"\(n(baseline))\" font-size=\"\(n(sizePx))\" fill-opacity=\"0\" "
            + "textLength=\"\(n(pen * scale))\" lengthAdjust=\"spacingAndGlyphs\" xml:space=\"preserve\">\(escaped(line.text))</text>"
        svg += "</svg>"
        return GlyphSurfaceOutput(svg: svg, width: width, height: height, baseline: baseline, glyphs: placed)
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
