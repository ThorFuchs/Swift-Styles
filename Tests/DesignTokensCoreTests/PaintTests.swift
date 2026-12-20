// SPDX-License-Identifier: Apache-2.0
import ColorKit
import DesignTokensCore
import Foundation
import Paint
import Testing

// Exercise the real, bundled tiles with two independently resolved palettes.
// These channel mappings are a test fixture, not default document semantics.
@Test(arguments: ["editorial", "midnight"])
func tokenColorsTravelThroughTheWholePaintCatalog(_ theme: String) throws {
    let values = try DTCGResolver.candidate().resolvePortable(context: ["theme": theme])
    let roles = try StyleBindings.candidate().roleBindings
    let links: [TileChannel: String] = [
        .background: "background", .primary: "labelColor", .secondary: "areaFill", .tertiary: "stroke"
    ]
    let catalog = try TileCatalog.bundled()
    #expect(catalog.patterns.count == 58)
    #expect(catalog.families.count == 14)
    var rejected = 0
    for pattern in catalog.patterns {
        let byKey = try catalog.pattern(pattern.key)
        let byID = try catalog.pattern(pattern.id)
        #expect(byID == pattern && byKey == pattern)
        var colors: [TileChannel: Color] = [:]
        for channel in pattern.channels {
            let role = try #require(links[channel])
            let color = try #require(roles[role].flatMap(values.color))
            try #require(color.alpha == 1)
            colors[channel] = Color(color)
        }
        let fill = TileFill(pattern: pattern.id, colors: colors, cellWidth: 12)
        let restored = try JSONDecoder().decode(TileFill.self, from: JSONEncoder().encode(fill))
        #expect(restored == fill)
        let svg = try pattern.svgPattern(id: "cell", fill: restored)
        #expect(svg.contains("<pattern"))
        for channel in pattern.channels {
            var broken = restored
            broken.colors[channel] = nil
            do {
                _ = try pattern.svgPattern(id: "cell", fill: broken)
                Issue.record("Missing channel accepted for \(pattern.id)")
            } catch TileSVGError.catalog(.missingChannel(let missing)) {
                #expect(missing == channel)
                rejected += 1
            }
        }
    }
    #expect(rejected == 169)
}
