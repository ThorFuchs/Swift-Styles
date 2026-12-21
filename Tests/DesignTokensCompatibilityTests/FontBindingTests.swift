// SPDX-License-Identifier: Apache-2.0
// Swift-DesignTokens PR #6 (9ab3771) FontBindingTests, unchanged except for the guard and the pack states:
// with Typography 4f51934, Plex and UnifrakturMaguntia ship in optional packs that this package does not link.
#if canImport(Typography)
// CT-D01: role → selector → exact face through Swift-Typography's public API only
// (no @testable), against the Swift-Fonts projection pinned by Typography.
import Foundation
import Testing
import Typography
import DesignTokens

private let sourceSansRegular = "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"
private let sourceSansItalic = "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462"
private let cascadiaRegular = "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"

@Test func fourRolesResolveToExactFaces() throws {
    let theme = try DTCGResolver.typographyCandidate().resolve()
    let bindings = try FontBindings.candidate()
    let resolver = try FaceResolver.bundled()

    let body = try theme.resolveTypography("font.body", bindings: bindings, resolver: resolver)
    #expect(body.style.fontFamily == "Source Sans 3")            // display label kept as written
    #expect(body.binding.query == .selector("sans.source"))      // selector separate from label and family ID
    #expect(body.face.familyID == "source-sans-3" && body.face.faceID == "source-sans-3/regular")
    #expect(body.face.sha256 == sourceSansRegular && body.face.canonicalSelector == "sans.source")
    #expect(body.request.size == 16 && body.request.unit == .cssPixel)
    #expect(body.sizePoints == 12 && body.lineHeightPoints == 15)  // 16 CSS px → 12 pt exactly once

    let emphasis = try theme.resolveTypography("font.emphasis", bindings: bindings, resolver: resolver)
    #expect(emphasis.face.faceID == "source-sans-3/italic" && emphasis.face.slope == .italic)
    #expect(emphasis.face.sha256 == sourceSansItalic && emphasis.face.postScriptName == "SourceSans3-It")

    let code = try theme.resolveTypography("font.code", bindings: bindings, resolver: resolver)
    #expect(code.style.fontFamily == "Cascadia Mono" && code.face.faceID == "cascadia-mono/regular")
    #expect(code.face.sha256 == cascadiaRegular && code.sizePoints == 10.5)

    // Legacy serialized FontReference keeps its family-ID meaning; same exact face as the selector.
    let legacy = try resolver.resolve(FaceRequest(FontReference(family: "source-sans-3", weight: 400), size: 16, unit: .cssPixel))
    #expect(legacy.sha256 == body.face.sha256 && legacy.sizePoints == 12 && legacy.canonicalSelector == nil)
    // Point input is never converted.
    #expect(try resolver.resolve(FaceRequest(.selector("sans.source"), size: 12)).sizePoints == 12)
}

@Test func aliasesAndComponentRolesKeepTheirTypes() throws {
    let theme = try DTCGResolver.typographyCandidate().resolve()
    let resolved = try theme.resolveTypography(bindings: FontBindings.candidate(), resolver: FaceResolver.bundled())
    #expect(resolved.map(\.role.description) == ["component.axisLabel.typography", "component.codeLabel.typography",
                                                 "component.dayLabel.typography", "font.body", "font.code", "font.emphasis"])
    let axis = resolved[0], codeLabel = resolved[1], day = resolved[2]
    #expect(axis.style == resolved[3].style && axis.face == resolved[3].face)       // alias chain to font.body
    #expect(codeLabel.binding.query == .familyID("cascadia-mono") && codeLabel.face.sha256 == cascadiaRegular)
    #expect(codeLabel.face.canonicalSelector == nil)
    #expect(day.sizePoints == 9 && day.letterSpacingPoints == 0.375 && abs(day.lineHeightPoints - 10.8) < 1e-12)
}

@Test func failuresAreTypedAndNeverFallBack() throws {
    let theme = try DTCGResolver.typographyCandidate().resolve()
    let resolver = try FaceResolver.bundled()
    func failure(_ role: TokenPath, _ binding: FontBinding?, theme: Theme = theme) -> TypographyResolutionError? {
        let b = FontBindings(status: "test", bindings: binding.map { [role: $0] } ?? [:])
        do { _ = try theme.resolveTypography(role, bindings: b, resolver: resolver); return nil } catch { return error }
    }
    #expect(failure("font.body", nil) == .unboundRole("font.body"))
    #expect(failure("font.missing", FontBinding(.selector("sans.source"))) == .missingToken("font.missing"))
    #expect(failure("primitive.font.sizeBody", FontBinding(.selector("sans.source"))) == .notTypography("primitive.font.sizeBody"))
    #expect(failure("font.body", FontBinding(.selector("sans.nope"))) == .selection("font.body", .unknown(.selector("sans.nope"))))
    // A family in a pack the host did not link is reported as such, never replaced by a base face.
    #expect(failure("font.body", FontBinding(.selector("sans.plex"))) ==
            .selection("font.body", .packNotLinked(familyID: "ibm-plex-sans", pack: "sans")))
    #expect(failure("font.body", FontBinding(.selector("blackletter.fraktur"))) ==
            .selection("font.body", .packNotLinked(familyID: "unifrakturmaguntia", pack: "blackletter")))
    // The display label is not a family ID or selector.
    #expect(failure("font.body", FontBinding(.familyID("Source Sans 3"))) == .selection("font.body", .unknown(.familyID("Source Sans 3"))))
    // Cascadia Mono has no italic: no synthesized slant, no other face.
    #expect(failure("font.code", FontBinding(.selector("mono.default"), slope: .italic)) ==
            .selection("font.code", .unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic)))
    // A text role cannot bind to an ornament family.
    #expect(failure("font.body", FontBinding(.familyID("ornaments.classic"))) ==
            .selection("font.body", .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament)))
    let bold = Theme(name: "t", values: ["font.body": .typography(TypographyStyle(fontFamily: "Source Sans 3", fontSize: 16,
                                                                                   fontWeight: 350, lineHeight: 1.2))])
    #expect(failure("font.body", FontBinding(.selector("sans.source")), theme: bold) ==
            .selection("font.body", .unavailableStyle(familyID: "source-sans-3", weight: 350, slope: .upright)))
    let huge = Theme(name: "t", values: ["font.body": .typography(TypographyStyle(fontFamily: "Source Sans 3", fontSize: 9000,
                                                                                   fontWeight: 400, lineHeight: 1.2))])
    #expect(failure("font.body", FontBinding(.selector("sans.source")), theme: huge) == .invalidRequest("font.body", .invalidSize))
}

@Test func historicalX07BStaysUnboundAndUnchanged() throws {
    // X07B still says "Liberation Sans", which is not a runtime family; it is never looked up as one.
    let theme = try DTCGResolver.candidate().resolve(context: ["theme": "editorial"])
    let label = try #require(StyleBindings.candidate().roleBindings["label"])
    #expect(theme.typography(label)?.fontFamily == "Liberation Sans")
    let resolver = try FaceResolver.bundled()
    // The X07B theme has no binding sidecar: its roles stay unbound, there is no implicit lookup.
    #expect(throws: TypographyResolutionError.unboundRole(label)) {
        try theme.resolveTypography(label, bindings: FontBindings(status: "x07b", bindings: [:]), resolver: resolver)
    }
    #expect(throws: FaceSelectionError.unknown(.familyID("Liberation Sans"))) {
        try resolver.resolve(FaceRequest(.familyID("Liberation Sans"), size: 16, unit: .cssPixel))
    }
}

@Test func bindingSidecarJSONRoundTripsAndRejectsUnknownVersions() throws {
    let bindings = try FontBindings.candidate()
    #expect(bindings.status == "candidate" && bindings.bindings.count == 6)
    let data = try JSONEncoder().encode(bindings)
    #expect(try JSONDecoder().decode(FontBindings.self, from: data) == bindings)
    let bad = Data(#"{"version":2,"status":"x","bindings":{}}"#.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(FontBindings.self, from: bad) }
    let ambiguous = Data(#"{"version":1,"status":"x","bindings":{"font.body":{"query":{"selector":"a","familyID":"b"}}}}"#.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(FontBindings.self, from: ambiguous) }
}
#endif
