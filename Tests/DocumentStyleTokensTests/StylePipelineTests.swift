// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
import DocumentStyleTokens
import Testing

@Test(arguments: [16.0, 18.0])
func bodyScaleRetainsItsUnitWhenTokensSupplyPixels(_ pixels: Double) throws {
    let source = PortableTheme(name: "Book", values: [
        "font.body": .typography(TypographyStyle(
            fontFamily: "Source Sans 3", fontSize: pixels, fontWeight: 400, lineHeight: 1.5))
    ])
    let map = DocumentStyleTokenMap(typography: [.body: "font.body"])
    for (theme, expected) in [(BuiltinThemes.all[0], ThemeLength(pixels, .px)),
                              (BuiltinThemes.readerPresets[0], ThemeLength(pixels / 16, .rem))] {
        let result = try map.resolve(source, in: theme)
        #expect(result.light.style(for: .body).size == expected)
        #expect(result.dark.style(for: .body).size == expected)
        let request = try #require(FontUseRequest.requests(for: result, mode: .light, roles: [.body]).first)
        #expect(request.familyName == "Source Sans 3")
        #expect(request.size == pixels * 0.75)
    }
}

@Test func tokenResolutionCannotEstablishFaceAvailability() throws {
    let tokens = try DTCGResolver.typographyCandidate().resolvePortable()
    let map = DocumentStyleTokenMap(typography: [.body: "font.body"])
    let theme = try map.resolve(tokens, in: BuiltinThemes.all[0])
    let requests = FontUseRequest.requests(for: theme, mode: .light, roles: [.body])
    let request = try #require(requests.first)
    func evidence(_ faces: [FontFaceIdentity]) -> ResourceEvidence {
        ResourceEvidence(theme: theme, mode: .light, profileVersion: "sample/1",
                         rendererVersion: "test/1", requests: requests,
                         availability: FontAvailabilitySnapshot(catalogRevision: "test", faces: faces),
                         purpose: .strictExport)
    }
    #expect(throws: ResourceEvidenceError.self) { try evidence([]).requireStrictExport() }
    // Synthetic identities test the contract. No font files are loaded in this test.
    let first = FontFaceIdentity(origin: .catalog, familyID: "source-sans-3",
                                 familyName: request.familyName, faceID: request.faceID,
                                 sha256: String(repeating: "a", count: 64))
    var second = first
    second.sha256 = String(repeating: "b", count: 64)
    try evidence([first]).requireStrictExport()
    #expect(evidence([first]).key != evidence([second]).key)
    #expect(throws: ResourceEvidenceError.self) { try evidence([first, second]).requireStrictExport() }
}
