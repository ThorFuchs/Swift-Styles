// SPDX-License-Identifier: Apache-2.0
// Shared by Baseline (published DesignTokens at main c8b2f10, tools 6.0) and the
// probe's compatibility facade (trait FontResolution). Both compile this file
// unchanged against `import DesignTokens`; the output must be byte-identical.
#if canImport(Typography)  // Baseline and FontResolution builds only; absent from portable graphs.
import ColorKit
import DesignTokens
import Foundation
import Paint
import Typography

enum GoldenSamples {
    static func values() -> [(String, TokenValue)] {
        let ink = RGBColor(red: 0.2, green: 0.25, blue: 0.3, alpha: 1)
        return [
            ("color", .color(ink)),
            ("dimension", .dimension(2)),
            ("number", .number(1.25)),
            ("font.default", .font(FontReference(family: "inter"))),
            ("font.boldItalic", .font(FontReference(family: "liberation-sans", weight: 700, italic: true))),
            ("paint.color", .paint(.color(ink))),
            ("paint.linearGradient", .paint(.linearGradient(angle: 90, stops: [
                GradientStop(offset: 0, color: ink), GradientStop(offset: 1, color: RGBColor(red: 1, green: 1, blue: 1, alpha: 0.5)),
            ]))),
            ("paint.pattern", .paint(.pattern(id: "dots.fine", foreground: ink, background: nil))),
            ("fontFamily", .fontFamily("Liberation Sans")),
            ("fontWeight", .fontWeight(600)),
            ("strokeStyle", .strokeStyle(.dashed)),
            ("typography", .typography(TypographyStyle(fontFamily: "Source Sans 3", fontSize: 16, fontWeight: 400,
                                                       letterSpacing: 0.5, lineHeight: 1.25))),
        ]
    }

    /// One line per sample: `<name> <json>`, encoded with `.sortedKeys`. Unsorted
    /// JSONEncoder output is not byte-stable between runs on Linux (hash-seeded key
    /// order), not even on main, so only the sorted form is compared byte for byte.
    static func render() throws -> String {
        var lines: [String] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func emit(_ name: String, _ value: some Encodable) throws {
            lines.append("\(name) " + String(decoding: try encoder.encode(value), as: UTF8.self))
        }
        for (name, value) in values() {
            try emit("value.\(name)", value)
            // Round trip through the decoder of the same API.
            let decoded = try JSONDecoder().decode(TokenValue.self, from: JSONEncoder().encode(value))
            precondition(decoded == value, "round trip \(name)")
        }
        try emit("theme.single", Theme(name: "editorial", values: ["font.body": .font(FontReference(family: "inter"))]))
        try emit("path", TokenPath("component.axisLabel.typography"))
        // The X07B candidate through the one DTCG resolver, values in path order.
        let resolver = try DTCGResolver.candidate()
        for context in ["editorial", "midnight"] {
            let theme = try resolver.resolve(context: ["theme": context])
            lines.append("resolved.\(context) name \(theme.name)")
            for path in theme.values.keys.sorted(by: { $0.description < $1.description }) {
                try emit("resolved.\(context).\(path)", theme.values[path]!)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
#endif
