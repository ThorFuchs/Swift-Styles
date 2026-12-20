// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens

/// Family names of the CT-D01 candidate tokens, read without a font provider.
public func candidateFamilies() throws -> [String: String] {
    let theme = try DTCGResolver.typographyCandidate().resolvePortable()
    return ["font.body", "font.code", "font.emphasis"].reduce(into: [:]) { $0[$1] = theme.fontFamily(TokenPath($1)) }
}

/// The first built-in theme with its body role taken from the candidate tokens.
public func bodyFromTokens() throws -> ResolvedRoleStyle {
    let tokens = try DTCGResolver.typographyCandidate().resolvePortable()
    let map = DocumentStyleTokenMap(typography: [.body: "font.body"])
    return try map.resolve(tokens, in: BuiltinThemes.all[0]).light.style(for: .body)
}
