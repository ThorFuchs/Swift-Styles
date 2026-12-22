// SPDX-License-Identifier: Apache-2.0
// The six built-in themes and four reader presets as DTCG 2025.10 resolver documents: they resolve
// strictly in both modes and read back equal, byte for byte.
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing

@Test func everyBuiltInThemeRoundTripsThroughDTCG() throws {
    let themes = BuiltinThemes.all + BuiltinThemes.readerPresets
    #expect(themes.count == 10)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    for theme in themes {
        let document = try StyleThemeDTCG.export(theme)
        // Through bytes, as another tool would read it.
        let reread = try JSONValue(data: encoder.encode(document))
        let back = try StyleThemeDTCG.import(reread)
        #expect(back == theme, "\(theme.name)")
        #expect(try encoder.encode(back) == encoder.encode(theme), "\(theme.name) stored JSON is unchanged")

        // A standard reader sees the same values: strict DTCG 2025.10, rem on the CSS base.
        let resolver = DTCGResolver(document: reread)
        let light = try resolver.resolveStrict(context: ["mode": "light"], pxPerRem: 16)
        let dark = try resolver.resolveStrict(context: ["mode": "dark"], pxPerRem: 16)
        for color in theme.colors {
            let path = TokenPath(StyleThemeDTCG.path(color.id)!)
            let target = color.alias.map { alias in theme.colors.first { $0.id == alias }! } ?? color
            for (resolved, hex) in [(light, target.light), (dark, target.dark)] {
                let rgb = try #require(resolved.color(path), "\(theme.name) \(color.id)")
                let expected = try #require(ThemeHex.rgb(hex))
                let got = [rgb.red, rgb.green, rgb.blue].reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
                #expect(got == expected, "\(theme.name) \(color.id)")
            }
        }
        for scale in theme.scales {
            let path = TokenPath(StyleThemeDTCG.path(scale.id)!)
            switch scale.unit {
            case .ratio: #expect(light.number(path) == scale.value)
            case .px: #expect(light.dimension(path) == scale.value)
            case .rem: #expect(light.dimension(path) == scale.value * 16)
            }
        }
        for font in theme.fonts {
            #expect(light[TokenPath(StyleThemeDTCG.path(font.id)!)] == .fontFamily(font.family))
        }
    }
}

@Test func anEditInTheTokensComesBackIntoTheTheme() throws {
    let theme = BuiltinThemes.all[0]
    guard case .object(var root) = try StyleThemeDTCG.export(theme),
          case .object(var sets)? = root["sets"], case .object(var set)? = sets["theme"],
          case .object(var tokens)? = set["sources"]?.arrayValue?.first,
          case .object(var color)? = tokens["color"], case .object(var ink)? = color["ink"] else {
        Issue.record("unexpected document shape")
        return
    }
    ink["$value"] = .object(["colorSpace": .string("srgb"), "components": .array([0, 0, 0.5].map(JSONValue.number)),
                             "alpha": .number(1)])
    color["ink"] = .object(ink)
    tokens["color"] = .object(color)
    set["sources"] = .array([.object(tokens)])
    sets["theme"] = .object(set)
    root["sets"] = .object(sets)
    let back = try StyleThemeDTCG.import(.object(root))
    #expect(back.colors.first { $0.id == "color/ink" }?.light == "#000080")
    #expect(back.colors.first { $0.id == "color/ink" }?.dark == theme.colors.first { $0.id == "color/ink" }?.dark)
    #expect(throws: StyleThemeDTCG.Failure.missingExtension) { try StyleThemeDTCG.import(.object([:])) }
}
