// SPDX-License-Identifier: Apache-2.0
// The diagram profile against the released font provider, through public API only: every role in every
// context, the shared reference faces, and the ways a binding or a stored face can fail.
#if canImport(Typography)
import DesignTokens
import Foundation
import Testing
import Typography

private let contexts: [[String: String]] = [[:], ["theme": "editorial"], ["theme": "midnight"]]
private let axis: TokenPath = "component.axisLabel.typography"

private struct Reference: Sendable {
    let selector: String, weight: Int, slope: FontSlope, pixels: Double, points: Double
    let family: String, postScriptName: String, sha256: String
}

/// The acceptance cases shared with Swift-Typography.
private let references = [
    Reference(selector: "sans.source", weight: 400, slope: .upright, pixels: 16, points: 12, family: "Source Sans 3",
              postScriptName: "SourceSans3-Regular", sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"),
    Reference(selector: "sans.source", weight: 700, slope: .upright, pixels: 16, points: 12, family: "Source Sans 3",
              postScriptName: "SourceSans3-Bold", sha256: "7776ddb9f3eb58683e59f28d558d8896b768c2d0c80799fb3f1c56c54dfd98c9"),
    Reference(selector: "sans.source", weight: 400, slope: .italic, pixels: 16, points: 12, family: "Source Sans 3",
              postScriptName: "SourceSans3-It", sha256: "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462"),
    Reference(selector: "mono.default", weight: 400, slope: .upright, pixels: 14, points: 10.5, family: "Cascadia Mono",
              postScriptName: "CascadiaMono-Regular", sha256: "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"),
]

/// The gap this profile closes: X07B's theme with CT-D01's bindings, which were made for another theme.
@Test func combiningTheOlderCandidatesBindsTwoOfEightRoles() throws {
    let resolver = try FaceResolver.bundled()
    let roles = try StyleBindings.candidate().typographyRoles
    let bindings = try FontBindings.candidate()
    for context in contexts {
        let theme = try DTCGResolver.candidate().resolve(context: context)
        var bound: [String] = []
        for role in roles {
            do {
                let resolved = try theme.resolveTypography(role, bindings: bindings, resolver: resolver)
                bound.append(role.components[1])
                #expect(resolved.style.fontFamily == "Liberation Sans" && resolved.face.familyID == "source-sans-3")
            } catch { #expect(error == .unboundRole(role)) }
        }
        #expect(bound == ["axisLabel", "dayLabel"])
        #expect(throws: TypographyResolutionError.unboundRole(roles[1])) {
            try theme.resolveTypography(roles: roles, bindings: bindings, resolver: resolver)
        }
    }
}

@Test func everyDiagramRoleResolvesInEveryContext() throws {
    let resolver = try FaceResolver.bundled()
    let profile = DiagramProfile.v1
    let roles = try profile.styleBindings().typographyRoles
    let bindings = try profile.fontBindings()
    #expect(roles.count == 8 && Set(roles).count == 8 && Set(bindings.bindings.keys) == Set(roles))
    var resolvedCount = 0
    for context in contexts {
        let theme = try profile.resolver().resolve(context: context)
        let resolved = try theme.resolveTypography(roles: roles, bindings: bindings, resolver: resolver)
        #expect(resolved.map(\.role) == roles)
        for item in resolved {
            #expect(item.binding == FontBinding(.selector("sans.source")))
            #expect(item.request.size == 16 && item.request.unit == .cssPixel && item.request.weight == 400)
            #expect(item.sizePoints == 12 && item.lineHeightPoints == 15 && item.letterSpacingPoints == 0)
            #expect(item.face.canonicalSelector == "sans.source" && item.face.slope == .upright)
            #expect(item.face.sha256 == references[0].sha256 && item.face.faceIndex == 0)
            // The label agrees with the name table of the file that was chosen.
            #expect(try resolver.outlineFace(item.request).familyName == item.style.fontFamily)
        }
        resolvedCount += resolved.count
    }
    #expect(resolvedCount == 24)
}

@Test(arguments: references)
private func aDiagramRoleReachesTheSharedReferenceFaces(_ expected: Reference) throws {
    let resolver = try FaceResolver.bundled()
    var theme = try DiagramProfile.v1.resolver().resolve()
    var bindings = try DiagramProfile.v1.fontBindings()
    theme.values[axis] = .typography(TypographyStyle(fontFamily: expected.family, fontSize: expected.pixels,
                                                     fontWeight: expected.weight, letterSpacing: 0.5, lineHeight: 1.4))
    bindings.bindings[axis] = FontBinding(.selector(expected.selector), slope: expected.slope)
    let item = try theme.resolveTypography(axis, bindings: bindings, resolver: resolver)
    #expect(item.face.postScriptName == expected.postScriptName)
    #expect(item.face.sha256 == expected.sha256 && item.face.faceIndex == 0)
    #expect(item.face.weight == expected.weight && item.face.slope == expected.slope)
    #expect(item.request.size == expected.pixels && item.request.unit == .cssPixel)
    #expect(item.sizePoints == expected.points && item.letterSpacingPoints == 0.375)
    #expect(abs(item.lineHeightPoints - expected.points * 1.4) < 1e-12)
    #expect(try resolver.outlineFace(item.request).familyName == expected.family)
    // A size that is already in points is not converted again.
    let points = try FaceRequest(item.request.query, weight: expected.weight, slope: expected.slope, size: expected.points)
    #expect(try resolver.resolve(points).sizePoints == expected.points)
    #expect(try resolver.measure("Office AV 0123", script: .latin, with: points)
            == resolver.measure("Office AV 0123", script: .latin, with: item.request))
}

@Test func aMissingOrInvalidBindingIsATypedError() throws {
    let resolver = try FaceResolver.bundled()
    let profile = DiagramProfile.v1
    let theme = try profile.resolver().resolve()
    let roles = try profile.styleBindings().typographyRoles
    let complete = try profile.fontBindings()
    func failure(_ role: TokenPath, _ binding: FontBinding?) -> TypographyResolutionError? {
        var bindings = complete
        bindings.bindings[role] = binding
        do { _ = try theme.resolveTypography(roles: roles, bindings: bindings, resolver: resolver); return nil } catch { return error }
    }
    for role in roles {
        #expect(failure(role, nil) == .unboundRole(role))
        // The display name is neither a selector nor a family ID.
        #expect(failure(role, FontBinding(.familyID("Source Sans 3"))) == .selection(role, .unknown(.familyID("Source Sans 3"))))
        #expect(failure(role, FontBinding(.selector("Source Sans 3"))) == .selection(role, .unknown(.selector("Source Sans 3"))))
    }
    #expect(failure(axis, FontBinding(.selector("sans.plex")))
            == .selection(axis, .packNotLinked(familyID: "ibm-plex-sans", pack: "sans")))
    #expect(failure(axis, FontBinding(.selector("mono.default"), slope: .italic))
            == .selection(axis, .unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic)))
}

/// `sans.rounded` named Quicksand up to Swift-Fonts 0.3.0 and names Comfortaa from 0.3.1 on.
@Test func aRoundedSelectorIsNotAStoredQuicksand() throws {
    let resolver = try FaceResolver.bundled()
    let theme = try DiagramProfile.v1.resolver().resolve()
    var bindings = try DiagramProfile.v1.fontBindings()
    bindings.bindings[axis] = FontBinding(.selector("sans.rounded"))
    #expect(throws: TypographyResolutionError.selection(axis, .packNotLinked(familyID: "comfortaa", pack: "sans"))) {
        try theme.resolveTypography(axis, bindings: bindings, resolver: resolver)
    }
    bindings.bindings[axis] = FontBinding(.familyID("quicksand"))
    let saved = try JSONEncoder().encode(bindings)
    #expect(throws: TypographyResolutionError.selection(axis, .unknown(.familyID("quicksand")))) {
        try theme.resolveTypography(axis, bindings: bindings, resolver: resolver)
    }
    // The stored choice is unchanged after the failure and after a round trip.
    #expect(bindings.bindings[axis]?.query == .familyID("quicksand"))
    #expect(try JSONDecoder().decode(FontBindings.self, from: saved) == bindings)
}

/// A selector may answer another file after a provider update; a saved digest may not.
@Test func aSavedFaceIsCheckedByDigestAndIndex() throws {
    let resolver = try FaceResolver.bundled()
    let theme = try DiagramProfile.v1.resolver().resolve()
    let face = try theme.resolveTypography(axis, bindings: DiagramProfile.v1.fontBindings(), resolver: resolver).face
    let family = FontQuery.familyID(face.familyID)
    let reopened = try resolver.outlineFace(family, sha256: face.sha256, faceIndex: face.faceIndex, weight: face.weight)
    #expect(reopened.face.faceID == face.faceID && reopened.face.sha256 == face.sha256)
    #expect(reopened.face.query == family && reopened.face.canonicalSelector == nil)
    let wrong = String(repeating: "0", count: 64)
    #expect(throws: GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: wrong, faceIndex: 0)) {
        _ = try resolver.outlineFace(family, sha256: wrong)
    }
    #expect(throws: GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: face.sha256, faceIndex: 1)) {
        _ = try resolver.outlineFace(family, sha256: face.sha256, faceIndex: 1)
    }
}

@Test func profileDocumentsRoundTripAndTwoBindingsForOnePathAreRefused() throws {
    let bindings = try DiagramProfile.v1.fontBindings()
    #expect(bindings.version == 1 && bindings.status == "candidate")
    #expect(try JSONDecoder().decode(FontBindings.self, from: JSONEncoder().encode(bindings)) == bindings)
    let theme = try DiagramProfile.v1.resolver().resolve(context: ["theme": "midnight"])
    #expect(try JSONDecoder().decode(Theme.self, from: JSONEncoder().encode(theme)) == theme)
    let twice = Data(#"{"version":1,"status":"x","bindings":{"a.b":{"query":{"selector":"sans.source"}},"a..b":{"query":{"selector":"mono.default"}}}}"#.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(FontBindings.self, from: twice) }
}

/// Inter is in the Sans pack. Without it every role names the pack, and no other face steps in. Client 10 links it.
@Test func theRoundedProfileNamesItsFontPack() throws {
    let resolver = try FaceResolver.bundled(), profile = DiagramProfile.rounded
    let roles = try profile.styleBindings().typographyRoles, bindings = try profile.fontBindings()
    #expect(Set(bindings.bindings.keys) == Set(roles))
    for context in contexts {
        let theme = try profile.resolver().resolve(context: context)
        #expect(try profile.styleBindings().shape(in: theme) == profile.styleBindings().shape(in: profile.resolver().resolveStrict(context: context)))
        for role in roles {
            #expect(throws: TypographyResolutionError.selection(role, .packNotLinked(familyID: "inter", pack: "sans"))) {
                try theme.resolveTypography(role, bindings: bindings, resolver: resolver)
            }
        }
    }
}
#endif
