// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import ModelClient
import Testing

@Test func allBuiltinThemesResolve() throws {
    let prefixes = try builtinIdentityPrefixes()
    print("identity prefixes:", prefixes.joined(separator: " "))
    #expect(prefixes.count == 6)
    #expect(Set(prefixes).count == 6)
}

@Test func bodyFontIsAPortableFamilyName() throws {
    let resolved = try ResolvedTheme(BuiltinThemes.all[0])
    #expect(resolved.light.style(for: .body).font?.family.isEmpty == false)
}
