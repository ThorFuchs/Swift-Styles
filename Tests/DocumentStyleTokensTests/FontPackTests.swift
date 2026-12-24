// SPDX-License-Identifier: Apache-2.0
// Faces in opt-in runtime packs: the checkout reader keeps the pack, verifies the file at its real
// location, and tells a pack that isn't linked apart from a missing file or other bytes.
// Synthetic bytes only: the model tests ship no font files.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

private struct PackProvider {
    let root: URL
    let projection: FontCatalogProjection
    let base = Data("base regular bytes".utf8)
    let italic = Data("packed italic bytes, variable".utf8)

    init() throws {
        root = try Petrol.temporaryDirectory()
        let baseDir = root.appendingPathComponent(FontCatalogProjection.fontsDirectory + "Demo")
        let packDir = root.appendingPathComponent("Sources/FontPacks/Sans/Fonts/plex-demo")
        for directory in [baseDir, packDir] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try base.write(to: baseDir.appendingPathComponent("Demo-Regular.otf"))
        try italic.write(to: packDir.appendingPathComponent("PlexDemo-Italic[wdth,wght].ttf"))
        let json: [String: Any] = [
            "schemaVersion": 1, "catalogRevision": "R1-TEST",
            "families": [
                ["familyID": "demo-sans", "selector": "sans.demo", "displayName": "Demo Sans", "category": "sans",
                 "state": "runtime", "runtime": ["license": "OFL-1.1", "faces": [
                    ["faceID": "demo-sans/regular", "path": "Demo/Demo-Regular.otf", "sha256": ResourceDigest.sha256(base),
                     "faceIndex": 0, "weight": 400, "style": "upright"]]]],
                ["familyID": "plex-demo", "selector": "sans.plexdemo", "displayName": "Plex Demo", "category": "sans",
                 "state": "runtime", "runtime": ["pack": "sans", "license": "OFL-1.1", "faces": [
                    ["faceID": "plex-demo/italic", "path": "plex-demo/PlexDemo-Italic[wdth,wght].ttf",
                     "sha256": ResourceDigest.sha256(italic), "faceIndex": 0, "weight": 400, "style": "italic"]]]],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        projection = try FontCatalogProjection(data: data)
    }

    var studio: FontStudio { FontStudio(projection: projection, revision: "abc123") }
}

@Test func baseAndPackedFacesVerifyAtTheirRealLocations() throws {
    let provider = try PackProvider()
    let (faces, unavailable) = provider.studio.verifiedFaces(files: .checkout(provider.root))
    #expect(unavailable.isEmpty)
    #expect(faces.map(\.faceID) == ["demo-sans/regular", "plex-demo/italic"])
    let packed = try #require(faces.last)
    #expect(packed.pack == "sans" && packed.faceIndex == 0 && packed.sha256 == ResourceDigest.sha256(provider.italic))
    #expect(packed.file == "Sources/FontPacks/Sans/Fonts/plex-demo/PlexDemo-Italic[wdth,wght].ttf")
    #expect(faces.first?.pack == nil && faces.first?.file == FontCatalogProjection.fontsDirectory + "Demo/Demo-Regular.otf")
}

@Test func withoutThePackTheFamilyStaysDiscoverableAndIsReportedAsNotLinked() throws {
    let provider = try PackProvider()
    #expect(provider.studio.discover(query: "plex").map(\.state) == ["runtime"])
    let without = provider.studio.verifiedFaces(files: .checkout(provider.root, linked: []))
    #expect(without.faces.map(\.faceID) == ["demo-sans/regular"])
    #expect(without.unavailable["plex-demo/italic"] == .packNotLinked(pack: "sans"))
    // A fresh context with the pack resolves the exact face; nothing negative is remembered.
    let with = provider.studio.verifiedFaces(files: .checkout(provider.root, linked: ["sans"]))
    #expect(with.faces.map(\.faceID) == ["demo-sans/regular", "plex-demo/italic"] && with.unavailable.isEmpty)
    // A host-supplied pack directory, as from a linked pack bundle, works the same way.
    let bundle = FontFileRoots(base: nil, packs: ["sans": provider.root.appendingPathComponent("Sources/FontPacks/Sans/Fonts")])
    let viaBundle = provider.studio.verifiedFaces(files: bundle)
    #expect(viaBundle.faces.map(\.faceID) == ["plex-demo/italic"])
    #expect(viaBundle.unavailable["demo-sans/regular"] == .fileMissing("Demo/Demo-Regular.otf"))
}

@Test func wrongBytesAreRefusedAndNothingFallsBackByName() throws {
    let provider = try PackProvider()
    let file = provider.root.appendingPathComponent("Sources/FontPacks/Sans/Fonts/plex-demo/PlexDemo-Italic[wdth,wght].ttf")
    try Data("other bytes".utf8).write(to: file)
    let result = provider.studio.verifiedFaces(files: .checkout(provider.root))
    #expect(result.unavailable["plex-demo/italic"]
            == .digestMismatch(expected: ResourceDigest.sha256(provider.italic), found: ResourceDigest.sha256(Data("other bytes".utf8))))
    #expect(!result.faces.contains { $0.familyName == "Plex Demo" })
    try FileManager.default.removeItem(at: file)
    #expect(provider.studio.verifiedFaces(files: .checkout(provider.root)).unavailable["plex-demo/italic"]
            == .fileMissing("plex-demo/PlexDemo-Italic[wdth,wght].ttf"))
}

@Test func selectionsKeepTheExactPackedFace() throws {
    let provider = try PackProvider()
    let packed = try #require(provider.studio.verifiedFaces(files: .checkout(provider.root)).faces.last)
    let binding = packed.binding(provider: provider.studio.provider, revision: "abc123", catalogRevision: "R1-TEST",
                                 generic: .sansSerif)
    #expect(binding.pack == "sans")
    let stored = try JSONDecoder().decode(FontResourceBinding.self, from: JSONEncoder().encode(binding))
    #expect(stored == binding && FontStudioFace(binding: stored).pack == "sans")
    // A base binding encodes no pack, so existing documents stay byte-identical.
    let base = try #require(provider.studio.verifiedFaces(files: .checkout(provider.root)).faces.first)
    let encoded = String(decoding: try JSONEncoder().encode(base.binding(provider: "p", revision: "r", catalogRevision: nil,
                                                                         generic: .sansSerif)), as: UTF8.self)
    #expect(!encoded.contains("pack"))
    let lookalike = FontStudioFace(origin: .personal, familyID: "plex-demo", familyName: "Plex Demo", faceID: "x",
                                   file: "mine.ttf", sha256: String(repeating: "a", count: 64), faceIndex: 0, weight: 400,
                                   style: "italic", license: "OFL-1.1", provenance: "mine")
    let selection = FontSelection(document: [FontStudioFace(binding: stored)], session: [lookalike])
    #expect(selection.entries.map(\.face.sha256) == [packed.sha256, lookalike.sha256])
    if case .ambiguous(let faces) = selection.lookup(familyName: "Plex Demo", weight: 400, style: "italic") {
        #expect(faces.count == 2)
    } else {
        Issue.record("same name with different bytes must stay ambiguous")
    }
}

@Test func aSingleInstalledFamilyVerifiesWithoutItsPack() throws {
    let provider = try PackProvider()
    let folder = provider.root.appendingPathComponent("Sources/FontPacks/Sans/Fonts")
    let files = FontFileRoots(base: nil, families: ["plex-demo": folder])
    let result = provider.studio.verifiedFaces(files: files)
    #expect(result.faces.map(\.faceID) == ["plex-demo/italic"] && result.faces.first?.pack == "sans")
    let face = try #require(result.faces.first), url = try #require(files.url(of: face))
    #expect(ResourceDigest.sha256(try Data(contentsOf: url)) == face.sha256)
    #expect(FontFileRoots(base: folder).url(of: face) == nil)
    // It fills in for a linked pack that lacks the family; the linked file wins where both exist.
    let empty = try Petrol.temporaryDirectory()
    #expect(provider.studio.verifiedFaces(files: FontFileRoots(base: nil, packs: ["sans": empty], families: ["plex-demo": folder]))
        .faces.map(\.faceID) == ["plex-demo/italic"])
    #expect(provider.studio.verifiedFaces(files: FontFileRoots(base: nil, packs: ["sans": folder], families: ["plex-demo": empty]))
        .faces.map(\.faceID) == ["plex-demo/italic"])
    let binding = try #require(result.faces.first).binding(provider: provider.studio.provider, revision: "abc123",
                                                           catalogRevision: "R1-TEST", generic: .sansSerif)
    #expect(provider.studio.reopen(binding, files: files).face?.sha256 == binding.sha256)
    #expect(provider.studio.reopen(binding, files: FontFileRoots(base: nil)) == .unavailable(binding, .packNotLinked(pack: "sans")))
}
