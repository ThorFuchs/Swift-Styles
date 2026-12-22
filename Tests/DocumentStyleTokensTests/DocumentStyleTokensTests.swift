// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing

@Test func bodyRoleTakesFamilyNameAndSizeFromTheToken() throws {
    let tokens = try DTCGResolver.typographyCandidate().resolvePortable()
    let theme = BuiltinThemes.all[0]
    let map = DocumentStyleTokenMap(typography: [.body: "font.body"])
    let overrides = try map.overrides(for: theme, tokens: tokens)
    #expect(overrides.fonts == ["font/body": "Source Sans 3"])
    #expect(overrides.scales == ["scale/body": 16])
    let resolved = try map.resolve(tokens, in: theme)
    #expect(resolved.light.style(for: .body).font?.family == "Source Sans 3")
    #expect(resolved.light.style(for: .body).size?.value == 16)
}

@Test func sharedResourceWithDifferentTokenValuesIsAnError() throws {
    // Built-in themes size body and code blocks from one scale step; the candidate
    // tokens give them 16 px and 14 px. The adapter refuses instead of picking one.
    let tokens = try DTCGResolver.typographyCandidate().resolvePortable()
    #expect(throws: DocumentStyleTokenError.conflictingResource("scale/body")) {
        try DocumentStyleTokenMap.typographyCandidate.overrides(for: BuiltinThemes.all[0], tokens: tokens)
    }
}

@Test func missingTokensAndRolesAreTyped() throws {
    let tokens = try DTCGResolver.typographyCandidate().resolvePortable()
    #expect(throws: DocumentStyleTokenError.missingTypography("font.unknown")) {
        try DocumentStyleTokenMap(typography: [.body: "font.unknown"]).overrides(for: BuiltinThemes.all[0], tokens: tokens)
    }
    #expect(throws: DocumentStyleTokenError.roleWithoutStyle(.emphasis)) {
        try DocumentStyleTokenMap(typography: [.emphasis: "font.emphasis"]).overrides(for: BuiltinThemes.all[0], tokens: tokens)
    }
}

/// A test-only colour source for the foundation's semantic aliases; not the provider's values.
private func foundationTokens(ink: String, paper: String) throws -> PortableTheme {
    func color(_ hex: String) -> JSONValue {
        let rgb = stride(from: 1, to: 7, by: 2).map { i -> JSONValue in
            let start = hex.index(hex.startIndex, offsetBy: i)
            return .number(Double(Int(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!) / 255)
        }
        return .object(["$type": .string("color"),
                        "$value": .object(["colorSpace": .string("srgb"), "components": .array(rgb), "alpha": .number(1)])])
    }
    let ramps: [String: [String: String]] = ["slate": ["950": ink, "700": "#404040", "200": "#D0D0D0"],
                                             "blue": ["600": "#0000C0"], "teal": ["600": "#008080"], "green": ["700": "#008000"],
                                             "red": ["700": "#C00000"], "amber": ["700": "#C08000"], "gray": ["300": "#B0B0B0"]]
    let colors = JSONValue.object(["color": .object([
        "named": .object(["white": color(paper)]), "ramp": .object(ramps.mapValues { .object($0.mapValues(color)) })])])
    return try DTCGResolver.foundation(colors: colors).resolveStrict()
}

@Test func theFoundationCrosswalkPatchesEveryBuiltInTheme() throws {
    let light = try foundationTokens(ink: "#101010", paper: "#FFFFFF")
    let dark = try foundationTokens(ink: "#F0F0F0", paper: "#121212")
    for theme in BuiltinThemes.all {
        let overrides = try DocumentStyleTokenMap.foundation.overrides(for: theme, tokens: light, dark: dark)
        #expect(overrides.colors["color/ink"] == .init(light: "#101010", dark: "#F0F0F0"), "\(theme.name)")
        #expect(overrides.colors["color/paper"] == .init(light: "#FFFFFF", dark: "#121212"))
        #expect(overrides.colors["color/accent"]?.light == "#0000C0")
        #expect(overrides.scales["scale/body"] == 16 && overrides.scales["scale/heading-1"] == 32)
        let resolved = try DocumentStyleTokenMap.foundation.resolve(light, dark: dark, in: theme)
        #expect(resolved.light.style(for: .body).font?.family == "Source Sans 3")
        // Aliases of a mapped colour, such as heading → accent, follow it.
        #expect(resolved.dark.style(for: .body).foreground?.hex == "#F0F0F0")
    }
    #expect(DocumentStyleTokenMap.foundation.colors.count + DocumentStyleTokenMap.foundationTokenOnlyColors.count == 10)
    // What a StyleTheme cannot carry is listed: 23 of the 37 dimensions, code, caption and label, five colours.
    let lost = DocumentStyleTokenMap.foundation.notCarried(light).map(\.description)
    #expect(lost.filter { $0.hasPrefix("dimension.") }.count == 23)
    #expect(lost.contains("typography.code") && lost.contains("typography.caption") && lost.contains("typography.label"))
    #expect(Set(lost.filter { $0.hasPrefix("color.semantic.") }) == Set(DocumentStyleTokenMap.foundationTokenOnlyColors.map(\.description)))
    // Without a colour source the crosswalk refuses instead of keeping the theme's colours silently.
    #expect(throws: DocumentStyleTokenError.missingColor("color.semantic.accent")) {
        try DocumentStyleTokenMap.foundation.overrides(for: BuiltinThemes.all[0], tokens: try DTCGResolver.foundation().resolveStrict())
    }
    #expect(throws: DocumentStyleTokenError.colorNotInTheme("color/missing")) {
        try DocumentStyleTokenMap(typography: [:], colors: ["color/missing": "color.semantic.missing"])
            .overrides(for: BuiltinThemes.all[0], tokens: light)
    }
}
