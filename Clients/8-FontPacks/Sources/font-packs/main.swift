// SPDX-License-Identifier: Apache-2.0
// Font Studio with an opt-in pack linked by the host, checked against Swift-Typography.
//
// Usage: font-packs [<output-dir>]
import DocumentStyleTokens
import Fonts
import FontPackSans
import Foundation
import Typography

var failures = 0
var lines: [String] = []
@MainActor func check(_ ok: Bool, _ name: String, _ detail: String = "") {
    let line = ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")"
    print(line)
    lines.append(line)
    if !ok { failures += 1 }
}

let projectionData = try Data(contentsOf: FontLibrary.directory.appendingPathComponent("catalog-projection.json"))
let projection = try FontCatalogProjection(data: projectionData)

// Evidence: the provider revision comes from this client's own resolution (the Swift-Fonts it built and
// loaded the projection from), never from a literal. A stale literal fails although every face verifies.
let resolvedURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Package.resolved").standardizedFileURL
let resolvedRevision = try FontStudio.resolvedRevision(packageResolved: Data(contentsOf: resolvedURL))
let studio = try FontStudio(projection: projection, packageResolved: Data(contentsOf: resolvedURL))
print("evidence: swift-fonts \(resolvedRevision), catalogue \(projection.catalogRevision)@\(projection.sourceCommit ?? "-"), "
      + "projection sha256 \(projection.sha256 ?? "-")")
check((try? studio.checkEvidence(resolvedRevision: resolvedRevision)) != nil,
      "the recorded provider revision is the resolved one", studio.revision)
let staleStudio = FontStudio(projection: projection, revision: "f68485ffdbfa18bd59a9cded4bae3dccc443b748")
check((try? staleStudio.checkEvidence(resolvedRevision: resolvedRevision)) == nil,
      "the Swift-Fonts 0.3.0 revision is refused as evidence for this projection")
let italicID = "ibm-plex-sans/italic"
let italicSHA = "0b94c5e981993764db32bf9c610ecc60cbd34ad77ec2f10ba03c64ab75124d8e"

// Discovery doesn't depend on what is linked.
let plex = studio.discover(query: "ibm-plex-sans").filter { $0.familyID == "ibm-plex-sans" }
check(plex.map(\.selector) == ["sans.plex"] && plex.first?.state == "runtime" && plex.first?.faceCount == 2,
      "IBM Plex Sans is discoverable as runtime with two faces", "\(plex)")

// The host supplies the packs it links: here the Sans pack's own resource bundle.
guard let sansRoot = FontPackSans.bundle.resourceURL?.appendingPathComponent("Fonts") else { fatalError("no Sans pack bundle") }
let linked = studio.verifiedFaces(files: FontFileRoots(base: FontLibrary.directory, packs: ["sans": sansRoot]))
let italic = linked.faces.first { $0.faceID == italicID }
check(italic?.pack == "sans" && italic?.sha256 == italicSHA && italic?.faceIndex == 0,
      "the packed italic verifies at its real location with its index and digest",
      linked.unavailable[italicID].map(String.init(describing:)) ?? "not offered")
check(linked.faces.contains { $0.faceID == "source-sans-3/regular" && $0.pack == nil }, "a base face still verifies")
check(linked.unavailable.values.contains(.packNotLinked(pack: "serif")), "faces of packs the host didn't link are packNotLinked")
check(!linked.unavailable.values.contains { if case .fileMissing = $0 { true } else { false } }
      && !linked.unavailable.values.contains { if case .digestMismatch = $0 { true } else { false } },
      "no linked file is missing or different")

// Without the pack: discoverable, distinctly not linked; a fresh context with it resolves again.
let baseOnly = studio.verifiedFaces(files: FontFileRoots(base: FontLibrary.directory))
check(baseOnly.unavailable[italicID] == .packNotLinked(pack: "sans"), "without the pack the italic is packNotLinked",
      baseOnly.unavailable[italicID].map(String.init(describing:)) ?? "offered")
let again = studio.verifiedFaces(files: FontFileRoots(base: FontLibrary.directory, packs: ["sans": sansRoot]))
check(again.faces.contains { $0.faceID == italicID }, "a fresh context with the pack resolves the exact face")

// Swift-Typography resolves the same exact face because the pack is linked; Serif is not.
let resolver = try FaceResolver.bundled()
do {
    // A variable face: Typography reaches it through its named instance, not the static-face digest path.
    let face = try resolver.outlineFace(FaceRequest(.selector("sans.plex"), weight: 400, slope: .italic, size: 12))
    check(face.face.faceID == italicID && face.face.sha256 == italicSHA, "Typography resolves the same packed face",
          "\(face.face.faceID) \(face.face.sha256.prefix(12))")
} catch {
    check(false, "Typography resolves the same packed face by digest", "\(error)")
}
do {
    _ = try resolver.outlineFace(FaceRequest(.selector("serif.plex"), size: 12))
    check(false, "Typography reports an unlinked pack", "resolved")
} catch {
    check("\(error)".contains("packNotLinked"), "Typography reports an unlinked pack as packNotLinked", "\(error)")
}

// sans.rounded (Swift-Fonts 0.3.1): a new selection resolves Comfortaa; a Quicksand binding saved against
// 0.3.0 keeps its identity and is reported unavailable, never answered with Comfortaa.
let rounded = studio.discover(query: "sans.rounded")
check(rounded.map(\.familyID) == ["comfortaa"] && rounded.first?.state == "runtime", "sans.rounded is Comfortaa", "\(rounded)")
let comfortaa = linked.faces.first { $0.familyID == "comfortaa" }
check(comfortaa?.pack == "sans", "Comfortaa verifies in the Sans pack")
do {
    let face = try resolver.outlineFace(FaceRequest(.selector("sans.rounded"), size: 12))
    check(face.face.faceID == comfortaa?.faceID && face.face.sha256 == comfortaa?.sha256,
          "Typography resolves sans.rounded to the same Comfortaa face", face.face.faceID)
} catch {
    check(false, "Typography resolves sans.rounded to the same Comfortaa face", "\(error)")
}
// Identity as Swift-Fonts 0.3.0 (f68485f) published it in its catalogue projection.
let quicksand = FontResourceBinding(
    provider: studio.provider, revision: "f68485ffdbfa18bd59a9cded4bae3dccc443b748", catalogRevision: "R1-VENDOR-R0",
    familyID: "quicksand", familyName: "Quicksand", faceID: "quicksand/light", faceIndex: 0,
    file: FontCatalogProjection.checkoutPath(pack: "sans", path: "quicksand/Quicksand[wght].ttf"),
    sha256: "39c9b64223561f56aaff6062a6f04063c4fc86809ad6768722c06614d977e1cc", weight: 300, style: "upright",
    generic: .sansSerif, license: "OFL-1.1", pack: "sans")
let reopened = studio.reopen(quicksand, files: FontFileRoots(base: FontLibrary.directory, packs: ["sans": sansRoot]))
check(reopened == .unavailable(quicksand, .notInCatalog(revision: studio.revision)),
      "a saved Quicksand binding is reported not in the catalogue, binding unchanged", "\(reopened)")
do {
    let face = try resolver.outlineFace(.selector("sans.rounded"), sha256: quicksand.sha256, faceIndex: 0)
    check(false, "Typography refuses the Quicksand identity", "resolved \(face.face.faceID)")
} catch {
    check(true, "Typography refuses the Quicksand identity instead of substituting", "\(error)")
    print("  \(error)")
}

// The binding keeps the pack; the selection keeps the exact identity.
if let italic {
    let binding = italic.binding(provider: studio.provider, revision: studio.revision,
                                 catalogRevision: projection.catalogRevision, generic: .sansSerif)
    let selection = FontSelection(document: [FontStudioFace(binding: binding)], session: [italic])
    check(binding.pack == "sans" && selection.entries.count == 1 && selection.entries[0].face.sha256 == italicSHA,
          "document and session share the exact packed face")
}

let output = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
if let output {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: output.appendingPathComponent("font-packs.txt"))
}
print(failures == 0 ? "all font pack checks passed" : "\(failures) font pack checks failed")
exit(failures == 0 ? 0 : 1)
