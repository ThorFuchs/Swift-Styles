// SPDX-License-Identifier: Apache-2.0
// `sans.rounded` changed family in Swift-Fonts 0.3.1: Quicksand (0.3.0) became Comfortaa. A new
// selection may resolve Comfortaa; a stored Quicksand binding must reopen with exactly its bytes or
// say why it can't, and is never swapped for Comfortaa. Also: provider evidence that is stale
// fails even when every face still verifies.
// Synthetic bytes only, modelled on the two public catalogue revisions; no font files ship here.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

private let quicksandBytes = Data("rounded sans, quicksand cut, variable wght".utf8)
private let comfortaaBytes = Data("rounded sans, comfortaa cut, variable wght".utf8)

/// A provider checkout at one revision: the base bundle is empty, the rounded family ships in the Sans pack.
private struct RoundedProvider {
    let root: URL
    let projectionData: Data
    let projection: FontCatalogProjection
    let revision: String

    init(quicksand: Bool, revision: String, linkSansPack: Bool = true) throws {
        self.revision = revision
        root = try Petrol.temporaryDirectory()
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(FontCatalogProjection.fontsDirectory), withIntermediateDirectories: true)
        let (familyID, name, faceID, file, bytes, weight) = quicksand
            ? ("quicksand", "Quicksand", "quicksand/light", "quicksand/Quicksand[wght].ttf", quicksandBytes, 300)
            : ("comfortaa", "Comfortaa", "comfortaa/regular", "comfortaa/Comfortaa[wght].ttf", comfortaaBytes, 400)
        if linkSansPack {
            let url = root.appendingPathComponent(FontCatalogProjection.packDirectory("sans") + file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url)
        }
        let json: [String: Any] = [
            "schemaVersion": 1, "catalogRevision": "R1-TEST",
            "catalogSource": ["path": "Catalog/FontCatalog-R1.json", "commit": "catalog-\(revision)"],
            "families": [
                ["familyID": familyID, "selector": "sans.rounded", "displayName": name, "category": "sans",
                 "state": "runtime", "runtime": ["pack": "sans", "license": "OFL-1.1", "faces": [
                    ["faceID": faceID, "path": file, "sha256": ResourceDigest.sha256(bytes), "faceIndex": 0,
                     "weight": weight, "style": "upright"]]]],
            ],
        ]
        projectionData = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        projection = try FontCatalogProjection(data: projectionData)
    }

    var studio: FontStudio { FontStudio(projection: projection, revision: revision) }
    var files: FontFileRoots { .checkout(root) }
}

/// The Quicksand binding a document saved against the earlier provider.
private func savedQuicksand() throws -> (binding: FontResourceBinding, old: RoundedProvider) {
    let old = try RoundedProvider(quicksand: true, revision: "f68485ffdbfa18bd59a9cded4bae3dccc443b748")
    let face = try #require(old.studio.verifiedFaces(files: old.files).faces.first)
    #expect(face.familyID == "quicksand")
    let binding = face.binding(provider: old.studio.provider, revision: old.revision,
                               catalogRevision: old.projection.catalogRevision, generic: .sansSerif)
    return (binding, old)
}

private func sources(binding: FontResourceBinding) throws -> StyleProjectSources {
    let resources = try JSONValue(data: JSONSerialization.data(withJSONObject: [
        "fonts": ["sans.rounded": JSONSerialization.jsonObject(with: JSONEncoder().encode(binding))],
    ]))
    return StyleProjectSources(resolver: .object([:]), resources: resources, styles: .object([:]))
}

@Test func aNewSelectionOfTheRoundedSelectorResolvesComfortaa() throws {
    let new = try RoundedProvider(quicksand: false, revision: "d08145f1361886ebb8929092bed45f4689ffdd21")
    #expect(new.studio.discover(query: "sans.rounded").map(\.familyID) == ["comfortaa"])
    let faces = new.studio.verifiedFaces(files: new.files).faces
    #expect(faces.map(\.faceID) == ["comfortaa/regular"])
    #expect(faces.first?.sha256 == ResourceDigest.sha256(comfortaaBytes))
}

@Test func aSavedQuicksandBindingIsNeverReplacedByComfortaa() throws {
    let (binding, _) = try savedQuicksand()
    let new = try RoundedProvider(quicksand: false, revision: "d08145f1361886ebb8929092bed45f4689ffdd21")
    // The new provider offers Comfortaa under the same selector; the stored face is still Quicksand's bytes.
    let reopened = new.studio.reopen(binding, files: new.files)
    #expect(reopened == .unavailable(binding, .notInCatalog(revision: new.revision)))
    #expect(reopened.face == nil)
    // The project keeps its binding: reopening reports, it doesn't rewrite.
    let project = try sources(binding: binding)
    #expect(new.studio.reopen(project, files: new.files) == ["sans.rounded": reopened])
    #expect(project.fontBindings["sans.rounded"] == binding)
}

@Test func aSavedQuicksandBindingReopensWithTheSameBytesWhereTheHostStillHasThem() throws {
    let (binding, old) = try savedQuicksand()
    let new = try RoundedProvider(quicksand: false, revision: "d08145f1361886ebb8929092bed45f4689ffdd21")
    // The newer catalogue doesn't list Quicksand, but the host's linked Sans pack still holds the bound file.
    let reopened = new.studio.reopen(binding, files: old.files)
    let face = try #require(reopened.face)
    #expect(face.sha256 == binding.sha256 && face.faceIndex == 0 && face.familyID == "quicksand")
    #expect(face.provenance == "\(binding.provider)@\(binding.revision)")
    // With the earlier catalogue the same binding is a verified catalogue face.
    #expect(old.studio.reopen(binding, files: old.files).face?.faceID == "quicksand/light")
}

@Test func aChangedFileIsADigestMismatchNotTheFace() throws {
    let (binding, old) = try savedQuicksand()
    let url = old.root.appendingPathComponent(binding.file)
    try Data("same name, other bytes".utf8).write(to: url)
    let new = try RoundedProvider(quicksand: false, revision: "d08145f1361886ebb8929092bed45f4689ffdd21")
    for studio in [old.studio, new.studio] {
        guard case .unavailable(let kept, .digestMismatch(let expected, let found)) = studio.reopen(binding, files: old.files)
        else { Issue.record("expected a digest mismatch"); continue }
        #expect(kept == binding && expected == binding.sha256 && found != binding.sha256)
    }
}

@Test func aMissingPackIsReportedAndLinkingItLaterReopensTheExactFace() throws {
    let (binding, old) = try savedQuicksand()
    let withoutPack = FontFileRoots.checkout(old.root, linked: [])
    #expect(old.studio.reopen(binding, files: withoutPack) == .unavailable(binding, .packNotLinked(pack: "sans")))
    // The host links the pack afterwards: a fresh call sees it, nothing was cached.
    #expect(old.studio.reopen(binding, files: .checkout(old.root, linked: ["sans"])).face?.sha256 == binding.sha256)
}

@Test func installingTheFileLaterReopensTheExactFaceAndOneSelectionHoldsBoth() throws {
    let (binding, _) = try savedQuicksand()
    let new = try RoundedProvider(quicksand: false, revision: "d08145f1361886ebb8929092bed45f4689ffdd21")
    #expect(new.studio.reopen(binding, files: new.files).face == nil)
    // The person installs the bound file themselves, with license and provenance; only its bytes identify it.
    var download = FontStudioFace(binding: binding)
    download.origin = .download
    download.provenance = "OFL release archive chosen by the person"
    let installed = try FontStudio.admit(download, bytes: quicksandBytes, chosen: true)
    let reopened = try #require(new.studio.reopen(binding, files: new.files, installed: [installed]).face)
    #expect(reopened.sha256 == binding.sha256 && reopened.familyName == "Quicksand")
    // Other bytes under the same name are refused at admission, so they can't be reopened in its place.
    #expect(throws: FontStudio.Refusal.self) { try FontStudio.admit(download, bytes: comfortaaBytes, chosen: true) }

    // Document and session: the stored Quicksand face and a newly chosen Comfortaa face stay apart.
    let comfortaa = try #require(new.studio.verifiedFaces(files: new.files).faces.first)
    let selection = FontSelection(project: try sources(binding: binding), session: [comfortaa, installed])
    #expect(selection.entries.map(\.face.familyName) == ["Quicksand", "Comfortaa"])
    #expect(selection.entries.map(\.inDocument) == [true, false])
    #expect(selection.entries[0].provenances.count == 2)  // the document's and the installed file's
    #expect(selection.conflicts.isEmpty)
    #expect(selection.lookup(familyName: "Quicksand", weight: 300, style: "upright") == .face(FontStudioFace(binding: binding)))
}

@Test func reopeningAfterARestartUsesOnlyWhatIsOnDisk() throws {
    let (binding, old) = try savedQuicksand()
    let directory = try Petrol.temporaryDirectory()
    try old.projectionData.write(to: directory.appendingPathComponent("catalog-projection.json"))
    try JSONEncoder().encode(binding).write(to: directory.appendingPathComponent("binding.json"))
    // A new process: the projection, the binding and the font files are read from disk; nothing is fetched.
    let projection = try FontCatalogProjection(data: Data(contentsOf: directory.appendingPathComponent("catalog-projection.json")))
    let stored = try JSONDecoder().decode(FontResourceBinding.self, from: Data(contentsOf: directory.appendingPathComponent("binding.json")))
    let studio = FontStudio(projection: projection, revision: old.revision)
    #expect(stored == binding)
    #expect(projection.sha256 == ResourceDigest.sha256(old.projectionData))
    #expect(studio.reopen(stored, files: old.files) == old.studio.reopen(binding, files: old.files))
    #expect(studio.reopen(stored, files: old.files).face?.faceID == "quicksand/light")
}

// MARK: - Provider evidence

private let resolvedFile = Data("""
{
  "originHash" : "0000",
  "pins" : [
    { "identity" : "swift-color", "kind" : "remoteSourceControl", "location" : "https://github.com/ThorFuchs/Swift-Color.git",
      "state" : { "revision" : "e2a41ddb06c46e7d96a5ddfcf3b45c03d72781ef", "version" : "0.2.0" } },
    { "identity" : "swift-fonts", "kind" : "remoteSourceControl", "location" : "https://github.com/ThorFuchs/Swift-Fonts.git",
      "state" : { "revision" : "d08145f1361886ebb8929092bed45f4689ffdd21", "version" : "0.3.1" } }
  ],
  "version" : 3
}
""".utf8)

@Test func staleProviderEvidenceFailsEvenWhenEveryFaceVerifies() throws {
    let provider = try RoundedProvider(quicksand: false, revision: "unused")
    let resolved = try FontStudio.resolvedRevision(packageResolved: resolvedFile)
    #expect(resolved == "d08145f1361886ebb8929092bed45f4689ffdd21")
    // The 0.3.0 revision a client used to pass by hand: the faces still verify, the evidence is wrong.
    let stale = FontStudio(projection: provider.projection, revision: "f68485ffdbfa18bd59a9cded4bae3dccc443b748")
    #expect(stale.verifiedFaces(files: provider.files).unavailable.isEmpty)
    #expect(throws: FontStudio.EvidenceError.staleRevision(recorded: stale.revision, resolved: resolved)) {
        try stale.checkEvidence(resolvedRevision: resolved)
    }
    // Read from the host's resolution, the evidence matches and new bindings carry it.
    let current = try FontStudio(projection: provider.projection, packageResolved: resolvedFile)
    try current.checkEvidence(resolvedRevision: resolved)
    try current.checkEvidence(resolvedRevision: String(resolved.prefix(7)))
    let face = try #require(current.verifiedFaces(files: provider.files).faces.first)
    #expect(face.binding(provider: current.provider, revision: current.revision, catalogRevision: nil, generic: .sansSerif)
        .revision == resolved)
    // Too short to be evidence, or no pin at all.
    #expect(throws: FontStudio.EvidenceError.self) {
        try FontStudio(projection: provider.projection, revision: "d08").checkEvidence(resolvedRevision: resolved)
    }
    #expect(throws: FontStudio.EvidenceError.providerNotResolved(identity: "swift-typography")) {
        try FontStudio.resolvedRevision(of: "swift-typography", packageResolved: resolvedFile)
    }
    #expect(throws: FontStudio.EvidenceError.unreadableResolution) {
        try FontStudio.resolvedRevision(packageResolved: Data("{}".utf8))
    }
}

@Test func theProjectionRecordsItsBytesAndCatalogueCommit() throws {
    let old = try RoundedProvider(quicksand: true, revision: "a")
    let new = try RoundedProvider(quicksand: false, revision: "b")
    // Both carry the same catalogue generation name; only the commit and the bytes tell them apart.
    #expect(old.projection.catalogRevision == new.projection.catalogRevision)
    #expect(old.projection.sourceCommit == "catalog-a" && new.projection.sourceCommit == "catalog-b")
    #expect(old.projection.sha256 != new.projection.sha256)
}
