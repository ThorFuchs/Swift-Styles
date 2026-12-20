// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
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
