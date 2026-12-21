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
    #expect(registry.resolve(old).availability == .digestMismatch("sun.svg"))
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

/// A provider in the extended manifest: a collection, resource revisions, statuses and a preview.
private func stickers() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("media-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let full = Data("full chair bytes".utf8), small = Data("small chair".utf8), lanyard = Data("lanyard".utf8)
    try full.write(to: directory.appendingPathComponent("chair.png"))
    try small.write(to: directory.appendingPathComponent("chair-24.png"))
    try lanyard.write(to: directory.appendingPathComponent("lanyard.png"))
    let manifest: [String: Any] = [
        "format": "swift-styles.media-provider/1", "provider": "test-stickers", "revision": "pack-3",
        "catalogRevision": "R1", "items": [
            ["id": "meetings.one-to-one", "title": "One to one", "license": "CC0-1.0", "provenance": "drawn for this test",
             "collection": "business-studio", "version": "1", "status": "admitted",
             "keywords": ["chair", "meeting"], "accessibilityLabel": "Two chairs facing each other",
             "variants": [
                ["name": "original", "file": "chair.png", "sha256": sha256(full), "mediaType": "image/png",
                 "role": "original", "width": 512, "height": 512, "bytes": full.count],
                ["name": "preview", "file": "chair-24.png", "sha256": sha256(small), "mediaType": "image/png",
                 "role": "preview", "width": 24, "height": 24, "bytes": small.count]]],
            ["id": "meetings.lanyard", "title": "Lanyard", "license": "pending", "provenance": "pilot",
             "collection": "business-studio", "version": "1", "status": "candidate",
             "variants": [["name": "original", "file": "lanyard.png", "sha256": sha256(lanyard), "mediaType": "image/png"]]],
        ]]
    try JSONSerialization.data(withJSONObject: manifest).write(to: directory.appendingPathComponent(OfflineMediaProvider.manifestName))
    return directory
}

@Test func aSelectionPinsCollectionRevisionsAndDigest() throws {
    let registry = MediaRegistry([try OfflineMediaProvider(directory: try stickers())])
    let chosen = try #require(registry.select(provider: "test-stickers", item: "meetings.one-to-one"))
    #expect(chosen.collection == "business-studio" && chosen.resourceRevision == "1" && chosen.catalogRevision == "R1")
    #expect(chosen.sha256 == sha256(Data("full chair bytes".utf8)))
    #expect(registry.resolve(chosen).availability == .available)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let saved = try encoder.encode(chosen)
    #expect(try encoder.encode(JSONDecoder().decode(MediaReference.self, from: saved)) == saved)
    // A reference without the new fields encodes exactly as before.
    let plain = String(decoding: try encoder.encode(MediaReference(provider: "p", id: "i", revision: "r")), as: UTF8.self)
    #expect(plain == #"{"id":"i","provider":"p","revision":"r"}"#)
}

@Test func everyMissIsItsOwnState() throws {
    let directory = try stickers()
    var registry = MediaRegistry([try OfflineMediaProvider(directory: directory)])
    let chosen = try #require(registry.select(provider: "test-stickers", item: "meetings.one-to-one"))
    var other = chosen
    other.collection = "home-office"
    #expect(registry.resolve(other).availability == .collectionMissing("home-office"))
    other = chosen
    other.resourceRevision = "2"
    #expect(registry.resolve(other).availability == .revisionUnavailable(stored: "2", installed: "1"))
    other = chosen
    other.sha256 = String(repeating: "0", count: 64)
    #expect(registry.resolve(other).availability == .selectionChanged(expected: other.sha256!, found: chosen.sha256!))
    let candidate = MediaReference(provider: "test-stickers", id: "meetings.lanyard", revision: "pack-3")
    #expect(registry.resolve(candidate).availability == .notAdmitted(.candidate))
    #expect(registry.select(provider: "test-stickers", item: "meetings.lanyard") == nil)
    registry.validate = { variant, _ in variant.mediaType == "image/png" ? "not a PNG" : nil }
    #expect(registry.resolve(chosen).availability == .invalidContent("not a PNG"))
    registry.validate = nil
    try FileManager.default.removeItem(at: directory.appendingPathComponent("chair.png"))
    #expect(registry.resolve(chosen).availability == .fileMissing("chair.png"))
    #expect(registry.resolve(chosen).reference == chosen)
}

@Test func searchAndPreviewWorkWithoutReadingFilesAndHonorAdmission() throws {
    let production = MediaRegistry([try OfflineMediaProvider(directory: try stickers())])
    #expect(production.search("chair").map(\.item.id) == ["meetings.one-to-one"])
    #expect(production.search("").map(\.item.id) == ["meetings.one-to-one"], "candidates stay out of production pickers")
    let review = MediaRegistry(production.providers.values.map { $0 }, admitting: [.admitted, .candidate])
    #expect(review.search("", collection: "business-studio").map(\.item.id) == ["meetings.one-to-one", "meetings.lanyard"], "provider order, then manifest order")
    let hit = try #require(production.search("meeting").first)
    let preview = production.preview(hit.reference)
    #expect(preview.availability == .available && preview.variant?.role == "preview" && preview.variant?.width == 24)
    #expect(hit.item.accessibilityLabel == "Two chairs facing each other")
}

@Test func supplyingTheProviderLaterResolvesWithoutAStaleMiss() throws {
    var registry = MediaRegistry()
    let stored = MediaReference(provider: "test-stickers", id: "meetings.one-to-one", revision: "pack-3",
                                collection: "business-studio", resourceRevision: "1",
                                sha256: sha256(Data("full chair bytes".utf8)))
    #expect(registry.resolve(stored).availability == .providerMissing)
    registry.register(try OfflineMediaProvider(directory: try stickers()))
    #expect(registry.resolve(stored).availability == .available)
}

@Test func aPickerFiltersByCategoryAndStoresOnlyWhatTheWindowChose() throws {
    let registry = MediaRegistry([try OfflineMediaProvider(directory: try stickers())])
    let categories = [MediaCategory(id: "stickers", title: "Stickers", providers: ["test-stickers"]),
                      MediaCategory(id: "illustrations", title: "Illustrations", providers: ["test-illustrations"])]
    var report = MediaPicker(registry: registry, categories: categories)
    var letter = report
    #expect(report.availableCategories.map(\.id) == ["stickers"], "a category without a linked provider is hidden")
    report.category = "illustrations"
    #expect(report.results.isEmpty)
    report.category = "stickers"
    #expect(report.collections == ["business-studio"])
    report.query = "chair"
    let hit = try #require(report.results.first)
    let stored = report.choose(hit)
    #expect(stored.sha256 != nil && report.chosenAvailability == .available)
    #expect(letter.chosen == nil, "another window's picker is untouched")
    letter.query = "lanyard"
    #expect(letter.results.isEmpty, "candidates stay hidden in production")
    report.clear()
    #expect(report.chosen == nil)
    // A model client without providers gets an empty picker, not an error.
    #expect(MediaPicker(registry: MediaRegistry(), categories: categories).results.isEmpty)
}
