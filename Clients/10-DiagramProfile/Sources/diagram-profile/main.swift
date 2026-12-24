// SPDX-License-Identifier: Apache-2.0
// The diagram profile from outside the package. Without a trait it reads the portable theme; with
// FontResolution it prints the role matrix before and after, and checks the reference faces against
// the bytes that are loaded.
//
// Usage: diagram-profile [<output-dir>]
import DesignTokensCore
import Foundation
#if FontResolution
import DesignTokens
import DocumentStyleTokens
import Fonts
import Typography
#endif

var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    print(ok ? "PASS \(name)" : "FAIL \(name): \(detail())")
    if !ok { failures += 1 }
}

let contexts: [(name: String, context: [String: String])] =
    [("default", [:]), ("editorial", ["theme": "editorial"]), ("midnight", ["theme": "midnight"])]
let profile = DiagramProfile.v1
let roles = try profile.styleBindings().typographyRoles
check(roles.count == 8 && Set(roles).count == 8, "\(profile.rawValue) names eight typography roles, each once")
for (name, context) in contexts {
    let theme = try profile.resolver().resolveStrict(context: context)
    check(roles.allSatisfy { theme.typography($0) != nil }, "\(name): every role has a typography value, without a font provider")
}

let shape = try DiagramProfile.rounded.styleBindings().shape(in: DiagramProfile.rounded.resolver().resolveStrict())
check(shape.markRadius > 0 && shape.node != nil, "the rounded profile has a shape", "\(shape)")
check(try profile.styleBindings().shape(in: profile.resolver().resolveStrict()) == .plain, "\(profile.rawValue) has none")

#if FontResolution
let resolver = try FaceResolver.bundled()

/// One line per context and role, with the exact face or the typed error.
@MainActor func matrix(_ tokens: DTCGResolver, _ bindings: FontBindings) throws -> (rows: [String], resolved: Int) {
    var rows = ["context\trole\tlabel\tpx\tweight\tresult\tpt\tindex\tsha256"], resolved = 0
    for (name, context) in contexts {
        let theme = try tokens.resolve(context: context)
        for role in roles {
            guard let style = theme.typography(role) else { rows.append("\(name)\t\(role)\tmissing"); continue }
            let head = "\(name)\t\(role)\t\(style.fontFamily)\t\(style.fontSize)\t\(style.fontWeight)"
            do {
                let face = try theme.resolveTypography(role, bindings: bindings, resolver: resolver).face
                rows.append("\(head)\t\(face.postScriptName)\t\(face.sizePoints)\t\(face.faceIndex)\t\(face.sha256)")
                resolved += 1
            } catch .unboundRole { rows.append("\(head)\tunboundRole\t-\t-\t-") }
        }
    }
    return (rows, resolved)
}

let before = try matrix(.candidate(), .candidate())
let after = try matrix(profile.resolver(), profile.fontBindings())
print("\nbefore: DTCGResolver.candidate() with FontBindings.candidate()\n" + before.rows.joined(separator: "\n"))
print("\nafter: \(profile.rawValue)\n" + after.rows.joined(separator: "\n") + "\n")
check(before.resolved == 6, "before: 2 of 8 roles per context", "\(before.resolved) of 24")
check(after.resolved == 24, "after: 8 of 8 roles per context", "\(after.resolved) of 24")

// The four reference cases, against the bytes the provider loads.
let catalog = try FontCatalog.bundled()
let references: [(selector: String, weight: Int, slope: FontSlope, px: Double, pt: Double, name: String, sha256: String)] = [
    ("sans.source", 400, .upright, 16, 12, "SourceSans3-Regular", "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"),
    ("sans.source", 700, .upright, 16, 12, "SourceSans3-Bold", "7776ddb9f3eb58683e59f28d558d8896b768c2d0c80799fb3f1c56c54dfd98c9"),
    ("sans.source", 400, .italic, 16, 12, "SourceSans3-It", "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462"),
    ("mono.default", 400, .upright, 14, 10.5, "CascadiaMono-Regular", "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"),
]
for r in references {
    let request = try FaceRequest(.selector(r.selector), weight: r.weight, slope: r.slope, size: r.px, unit: .cssPixel)
    let face = try resolver.resolve(request)
    let label = "\(r.selector) \(r.weight) \(r.slope.rawValue)"
    check(face.postScriptName == r.name && face.sha256 == r.sha256 && face.faceIndex == 0 && face.sizePoints == r.pt,
          "\(label) is \(r.name) at \(r.pt) pt", "\(face)")
    let descriptor = catalog.runtimeFamilies.flatMap(\.faces).first { $0.faceID.rawValue == face.faceID }
    let bytes = try descriptor.map { try Data(contentsOf: catalog.url(of: $0)) } ?? Data()
    check(ResourceDigest.sha256(bytes) == face.sha256, "\(label): the loaded file has that digest")
    let run = try resolver.outlineFace(request).shape("Office AV 0123", script: .latin)
    check(run.advance > 0 && !run.glyphs.isEmpty, "\(label): shapes the reference text",  "\(run.advance)")
    // The same file opened from its bytes under the resolved identity; then with one bit changed.
    let identity = SuppliedFaceIdentity(sha256: face.sha256, faceIndex: face.faceIndex, postScriptName: face.postScriptName)
    check((try? OutlineFace(bytes: bytes, identity: identity)) != nil, "\(label): opens from bytes under that identity")
    var damaged = bytes
    if !damaged.isEmpty { damaged[damaged.count - 1] ^= 1 }
    do throws(SuppliedFaceError) {
        _ = try OutlineFace(bytes: damaged, identity: identity)
        check(false, "\(label): changed bytes are refused", "opened")
    } catch {
        check(error == .hashMismatch(expected: face.sha256, actual: ResourceDigest.sha256(damaged)),
              "\(label): changed bytes are refused", "\(error)")
    }
}

// sans.rounded: Comfortaa where the Sans pack is linked, a typed error elsewhere, Quicksand nowhere.
let axis: TokenPath = "component.axisLabel.typography"
let theme = try profile.resolver().resolve()
var custom = try profile.fontBindings()
custom.bindings[axis] = FontBinding(.selector("sans.rounded"))
#if SansPack
let rounded = try theme.resolveTypography(axis, bindings: custom, resolver: resolver).face
check(rounded.faceID == "comfortaa/regular", "sans.rounded is Comfortaa with the Sans pack", rounded.faceID)
check(rounded.variation == [FontAxisValue("wght", 400)], "a variable face reports its axis position", "\(rounded.variation)")
#else
do throws(TypographyResolutionError) {
    let face = try theme.resolveTypography(axis, bindings: custom, resolver: resolver).face
    check(false, "sans.rounded needs the Sans pack", "resolved \(face.faceID)")
} catch {
    check(error == .selection(axis, .packNotLinked(familyID: "comfortaa", pack: "sans")), "sans.rounded needs the Sans pack", "\(error)")
}
#endif
// The rounded profile: Inter for all eight roles with the Sans pack, a typed error without it.
let round = DiagramProfile.rounded
let roundFonts = try round.fontBindings()
for (name, context) in contexts {
    let theme = try round.resolver().resolve(context: context)
    #if SansPack
    let runs = try theme.resolveTypography(roles: roles, bindings: roundFonts, resolver: resolver)
    check(runs.count == 8 && runs.allSatisfy { $0.face.faceID == "inter/regular" && $0.sizePoints == 12 },
          "\(name): \(round.rawValue) draws Inter", "\(runs.map(\.face.faceID))")
    #else
    do throws(TypographyResolutionError) {
        let face = try theme.resolveTypography(axis, bindings: roundFonts, resolver: resolver).face
        check(false, "\(name): \(round.rawValue) needs the Sans pack", "resolved \(face.faceID)")
    } catch {
        check(error == .selection(axis, .packNotLinked(familyID: "inter", pack: "sans")), "\(name): \(round.rawValue) needs the Sans pack", "\(error)")
    }
    #endif
}
// Identity as Swift-Fonts 0.3.0 published it.
let quicksand = "39c9b64223561f56aaff6062a6f04063c4fc86809ad6768722c06614d977e1cc"
#if SansPack
let refusal = GlyphGeometryError.identityNotInFamily(familyID: "comfortaa", sha256: quicksand, faceIndex: 0)
#else
let refusal = GlyphGeometryError.selection(.packNotLinked(familyID: "comfortaa", pack: "sans"))
#endif
do throws(GlyphGeometryError) {
    let face = try resolver.outlineFace(.selector("sans.rounded"), sha256: quicksand).face
    check(false, "a saved Quicksand digest is refused", "resolved \(face.faceID)")
} catch {
    check(error == refusal, "a saved Quicksand digest is refused", "\(error)")
}

if let output = CommandLine.arguments.dropFirst().first.map({ URL(fileURLWithPath: $0) }) {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for (name, rows) in [("before", before.rows), ("after", after.rows)] {
        try Data((rows.joined(separator: "\n") + "\n").utf8).write(to: output.appendingPathComponent("roles-\(name).tsv"))
    }
}
#endif
print(failures == 0 ? "all checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
