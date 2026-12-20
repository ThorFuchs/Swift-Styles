// SPDX-License-Identifier: Apache-2.0
// Motifs from an offline provider: stored references survive a missing provider, bytes are
// checked, and a style never changes a motif.
import DocumentMedia
import DocumentStyleTokens
import Foundation
import Testing

/// A provider folder with one test motif drawn for this test (no third-party artwork).
private func provider(revision: String = "r1") throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("media-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let svg = Data(##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle cx="5" cy="5" r="4" fill="#E4572E"/></svg>"##.utf8)
    try svg.write(to: directory.appendingPathComponent("sun.svg"))
    let manifest = """
    {"format": "swift-styles.media-provider/1", "provider": "test-stickers", "revision": "\(revision)",
     "items": [{"id": "sun", "title": "Sun", "license": "CC0-1.0", "provenance": "drawn for this test",
                "variants": [{"name": "color", "file": "sun.svg", "sha256": "\(sha256(svg))", "mediaType": "image/svg+xml"}]}]}
    """
    try Data(manifest.utf8).write(to: directory.appendingPathComponent(OfflineMediaProvider.manifestName))
    return directory
}

private func sha256(_ data: Data) -> String { ResourceDigest.sha256(data) }

@Test func aStoredMotifResolvesWithItsBytes() throws {
    let registry = MediaRegistry([try OfflineMediaProvider(directory: try provider())])
    let reference = try #require(registry.reference(provider: "test-stickers", item: "sun"))
    #expect(reference == MediaReference(provider: "test-stickers", id: "sun", revision: "r1"))
    let resolved = registry.resolve(reference)
    #expect(resolved.availability == .available)
    #expect(resolved.variant?.mediaType == "image/svg+xml")
    #expect(String(decoding: try #require(resolved.data), as: UTF8.self).contains("#E4572E"))
    #expect(registry.catalog.map(\.item.id) == ["sun"])
}

@Test func withoutTheProviderTheReferenceIsKeptAsStored() throws {
    let stored = MediaReference(provider: "swift-illustrations", id: "harbor/evening", revision: "abc123", variant: "wide")
    let resolved = MediaRegistry().resolve(stored)
    #expect(resolved.availability == .providerMissing)
    #expect(resolved.reference == stored && resolved.data == nil)
    let data = try JSONEncoder().encode(resolved.reference)
    #expect(try JSONDecoder().decode(MediaReference.self, from: data) == stored)
}

@Test func changedBytesAndMissingPartsAreReported() throws {
    let directory = try provider(revision: "r2")
    let registry = MediaRegistry([try OfflineMediaProvider(directory: directory)])
    let old = MediaReference(provider: "test-stickers", id: "sun", revision: "r1")
    #expect(registry.resolve(old).installedRevision == "r2")
    #expect(registry.resolve(old).reference.revision == "r1", "the reference keeps the revision it was chosen at")
    #expect(registry.resolve(MediaReference(provider: "test-stickers", id: "moon", revision: "r2")).availability == .itemMissing)
    #expect(registry.resolve(MediaReference(provider: "test-stickers", id: "sun", revision: "r2", variant: "outline")).availability
            == .variantMissing("outline"))
    try Data("<svg/>".utf8).write(to: directory.appendingPathComponent("sun.svg"))
    #expect(registry.resolve(old).availability == .fileUnverified("sun.svg"))
}

@Test func aManifestWithoutRightsOrWithEscapingPathsIsRefused() throws {
    let directory = try provider()
    let url = directory.appendingPathComponent(OfflineMediaProvider.manifestName)
    let text = try String(contentsOf: url, encoding: .utf8)
    try Data(text.replacingOccurrences(of: "CC0-1.0", with: "").utf8).write(to: url)
    #expect(throws: OfflineMediaProvider.Failure.invalidItem("sun")) { try OfflineMediaProvider(directory: directory) }
    try Data(text.replacingOccurrences(of: "\"file\": \"sun.svg\"", with: "\"file\": \"../sun.svg\"").utf8).write(to: url)
    #expect(throws: OfflineMediaProvider.Failure.invalidItem("sun")) { try OfflineMediaProvider(directory: directory) }
}

@Test func aStyleNeverChangesAMotif() throws {
    let registry = MediaRegistry([try OfflineMediaProvider(directory: try provider())])
    let reference = try #require(registry.reference(provider: "test-stickers", item: "sun"))
    let before = registry.resolve(reference)
    let petrol = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples/Petrol")
    let sources = try StyleProjectSources(
        resolver: Data(contentsOf: petrol.appendingPathComponent("petrol.resolver.json")),
        resources: Data(contentsOf: petrol.appendingPathComponent("petrol.resources.json")),
        styles: Data(contentsOf: petrol.appendingPathComponent("petrol.styles.json")))
    var draft = StyleProjectDraft(sources: sources)
    try draft.setColor("color.ink", mode: .light, hex: "#E4572E")
    for project in [sources, draft.sources] {
        let compiled = try project.compile()
        let css = try compiled.css(mode: .light).source
        #expect(!css.contains("sun.svg") && !css.contains("test-stickers"), "styles name no motif")
        #expect(registry.resolve(reference) == before, "the motif's bytes stay as the provider ships them")
    }
}
