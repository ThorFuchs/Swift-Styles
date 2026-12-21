// SPDX-License-Identifier: Apache-2.0
// The Graphics-Design foundation scale read by the strict DTCG 2025.10 resolver. Paths are verbatim;
// concrete colours come from the colour provider and are supplied here as a test-only fixture.
import ColorKit
import DesignTokensCore
import Foundation
import Testing

@Test func theFoundationScaleResolvesStrictlyWithItsOriginalPaths() throws {
    let resolver = try DTCGResolver.foundation()
    #expect(try resolver.profile() == .resolver2025_10)
    let theme = try resolver.resolveStrict()
    #expect(theme.values.count == 75)
    let groups = Dictionary(grouping: theme.values.keys.map(\.description)) { path in
        path.split(separator: ".").prefix(path.hasPrefix("typography") ? 1 : 2).joined(separator: ".")
    }.mapValues(\.count)
    #expect(groups == ["dimension.font": 7, "dimension.space": 8, "dimension.stroke": 7, "dimension.marker": 7,
                       "dimension.radius": 8, "font.family": 18, "font.role": 10, "font.weight": 4, "typography": 6])
    // Steps keep their own names; no renumbering against other scales.
    #expect(theme.dimension("dimension.space.m") == 12 && theme.dimension("dimension.space.l") == 16)
    #expect(theme.dimension("dimension.space.none") == 0 && theme.dimension("dimension.radius.none") == 0)
    #expect(theme.dimension("dimension.stroke.2xs") == 0.5)
    #expect(theme[TokenPath("font.role.code")] == .fontFamily("Cascadia Mono"))
    #expect(theme[TokenPath("font.weight.semibold")] == .fontWeight(600))
    let body = try #require(theme.typography("typography.body"))
    #expect(body.fontFamily == "Source Sans 3" && body.fontSize == 16)
    let code = try #require(theme.typography("typography.code"))
    #expect(code.fontFamily == "Cascadia Mono" && code.fontSize == 14)
    // No colour is bundled.
    #expect(!theme.values.keys.contains { $0.description.hasPrefix("color.") })
}

@Test func semanticColorsResolveOnlyAgainstASuppliedColorSource() throws {
    func color(_ hex: String) -> JSONValue {
        let rgb = stride(from: 1, to: 7, by: 2).map { i -> JSONValue in
            let start = hex.index(hex.startIndex, offsetBy: i)
            return .number(Double(Int(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!) / 255)
        }
        return .object(["$type": .string("color"),
                        "$value": .object(["colorSpace": .string("srgb"), "components": .array(rgb), "alpha": .number(1)])])
    }
    // Test-only values, not the provider's.
    let ramps: [String: [String: String]] = ["slate": ["950": "#101010", "700": "#404040", "200": "#D0D0D0"],
                                             "blue": ["600": "#0000C0"], "teal": ["600": "#008080"], "green": ["700": "#008000"],
                                             "red": ["700": "#C00000"], "amber": ["700": "#C08000"], "gray": ["300": "#B0B0B0"]]
    let colors = JSONValue.object(["color": .object([
        "named": .object(["white": color("#FFFFFF")]),
        "ramp": .object(ramps.mapValues { .object($0.mapValues(color)) }),
    ])])
    let theme = try DTCGResolver.foundation(colors: colors).resolveStrict()
    let semantic = theme.values.keys.filter { $0.description.hasPrefix("color.semantic.") }
    #expect(semantic.count == 10 && theme.values.count == 75 + 10 + 10, "scale, semantic aliases and the ten supplied colours")
    #expect(theme.color("color.semantic.ink") == theme.color("color.ramp.slate.950"))
    #expect(theme.color("color.semantic.paper") == theme.color("color.named.white"))

    // A colour source that lacks a referenced ramp is an error, never a guessed colour.
    let partial = JSONValue.object(["color": .object(["named": .object(["white": color("#FFFFFF")])])])
    #expect(throws: DesignTokenError.self) { try DTCGResolver.foundation(colors: partial).resolveStrict() }
}
