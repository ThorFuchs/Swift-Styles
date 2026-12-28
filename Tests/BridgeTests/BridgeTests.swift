// SPDX-License-Identifier: Apache-2.0
import DesignTokens
import DesignTokensCore
import DocumentMedia
import DocumentStyles
import DocumentStyleTokens
import FontLibrary
import ResourceDelivery
import Testing
#if os(macOS)
import DocumentSharing
import DocumentStylesUI
import FontLibraryUI
import PaperAndGlass
#endif

// The code itself is tested in Swift-Style-Engine. Here every module has to be there under its old name, and its
// resources have to be found through the bridge.
@Test func aThemeResolvesFromTheBundledTokens() throws {
    let values = try DTCGResolver.typographyCandidate().resolvePortable()
    let mapping = DocumentStyleTokenMap(typography: [.body: "font.body"])
    let theme = try mapping.resolve(values, in: BuiltinThemes.readerPresets[0])
    #expect(theme.light.style(for: .body).size?.points == 12)
}

#if FontResolution
@Test func theFontTraitReachesTheEngine() {
    // This case of TokenValue exists only with the trait.
    _ = DesignTokens.TokenValue.font
}
#endif
