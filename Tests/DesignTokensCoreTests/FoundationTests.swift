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
    let ramps: [String: [String: String]] = [
        "slate": ["950": "#101010", "800": "#303030", "700": "#404040", "300": "#A0A0A0", "200": "#D0D0D0", "50": "#F8F8F8"],
        "blue": ["600": "#0000C0", "400": "#6060FF"], "teal": ["600": "#008080", "400": "#40C0C0"],
        "green": ["700": "#008000", "400": "#40C040"], "red": ["700": "#C00000", "400": "#FF6060"],
        "amber": ["700": "#C08000", "400": "#FFC040"], "gray": ["300": "#B0B0B0", "700": "#505050"]]
    let colors = JSONValue.object(["color": .object([
        "named": .object(["white": color("#FFFFFF")]),
        "ramp": .object(ramps.mapValues { .object($0.mapValues(color)) }),
    ])])
    let resolver = try DTCGResolver.foundation(colors: colors)
    #expect(resolver.modifiers == ["mode": ["dark", "light"]])
    let theme = try resolver.resolveStrict()
    #expect(try resolver.resolveStrict(context: ["mode": "light"]) == theme, "light is the default")
    let semantic = theme.values.keys.filter { $0.description.hasPrefix("color.semantic.") }
    #expect(semantic.count == 10 && theme.values.count == 75 + 10 + 19, "scale, semantic aliases and the supplied colours")
    #expect(theme.color("color.semantic.ink") == theme.color("color.ramp.slate.950"))
    #expect(theme.color("color.semantic.paper") == theme.color("color.named.white"))

    // Dark: the same ten roles, each on another ramp step, none left on its light value.
    let dark = try resolver.resolveStrict(context: ["mode": "dark"])
    let roles = ["paper", "ink", "muted", "rule", "accent", "secondary", "positive", "negative", "warning", "missing"]
    for role in roles {
        let path = TokenPath("color.semantic.\(role)")
        #expect(dark.color(path) != nil && dark.color(path) != theme.color(path), "\(role) has its own dark value")
    }
    #expect(dark.color("color.semantic.paper") == dark.color("color.ramp.slate.950"))
    #expect(dark.color("color.semantic.ink") == dark.color("color.ramp.slate.50"))
    #expect(dark.values.count == theme.values.count, "dark changes values, not paths")

    // A colour source that lacks a step only dark uses fails in dark, visibly; light still resolves.
    var lightOnly = ramps
    lightOnly["slate"]?["50"] = nil
    let noDarkInk = JSONValue.object(["color": .object([
        "named": .object(["white": color("#FFFFFF")]), "ramp": .object(lightOnly.mapValues { .object($0.mapValues(color)) })])])
    #expect(throws: DesignTokenError.missingAlias("color.ramp.slate.50")) {
        try DTCGResolver.foundation(colors: noDarkInk).resolveStrict(context: ["mode": "dark"])
    }
    #expect(try DTCGResolver.foundation(colors: noDarkInk).resolveStrict(context: ["mode": "light"]).values.count == 75 + 10 + 18)

    // A colour source that lacks a referenced ramp is an error, never a guessed colour.
    let partial = JSONValue.object(["color": .object(["named": .object(["white": color("#FFFFFF")])])])
    #expect(throws: DesignTokenError.self) { try DTCGResolver.foundation(colors: partial).resolveStrict() }
}

@Test func swiftColorsCatalogCompletesTheFoundationInBothModes() throws {
    let resolver = try DTCGResolver.foundationWithColorCatalog()
    let light = try resolver.resolveStrict()
    let dark = try resolver.resolveStrict(context: ["mode": "dark"])
    // All 414 Graphics-Design paths: 149 named, 180 ramp, 10 semantic, 75 scale.
    #expect(light.values.count == 414 && dark.values.count == 414)
    #expect(light.values.keys.filter { $0.description.hasPrefix("color.named.") }.count == 149)
    #expect(light.values.keys.filter { $0.description.hasPrefix("color.ramp.") }.count == 180)
    #expect(light.color("color.semantic.paper") == light.color("color.named.white"))
    #expect(light.color("color.semantic.ink") == light.color("color.ramp.slate.950"))
    #expect(dark.color("color.semantic.paper") == dark.color("color.ramp.slate.950"))
    #expect(dark.color("color.semantic.ink") == dark.color("color.ramp.slate.50"))
    // Text roles hold 4.5:1 on the paper in both modes, on the provider's own values.
    func luminance(_ c: RGBColor) -> Double {
        func f(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.red) + 0.7152 * f(c.green) + 0.0722 * f(c.blue)
    }
    for theme in [light, dark] {
        let paper = try #require(theme.color("color.semantic.paper"))
        for role in ["ink", "muted", "accent", "secondary", "positive", "negative", "warning"] {
            let text = try #require(theme.color(TokenPath("color.semantic.\(role)")))
            let (hi, lo) = (max(luminance(text), luminance(paper)), min(luminance(text), luminance(paper)))
            #expect((hi + 0.05) / (lo + 0.05) >= 4.5, "\(role) in \(theme.name)")
        }
    }
}
