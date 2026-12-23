// SPDX-License-Identifier: Apache-2.0
// Usage: resource-delivery <server> <store-dir>          loads from the server
//        resource-delivery --offline <store-dir>         reopens the store in a new process, no server
// Run through Scripts/check-resource-delivery.sh, which provides the server.
import DocumentStyleTokens
import Fonts
import Foundation
import ResourceDelivery
import Typography

var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: String = "") {
    print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    if !ok { failures += 1 }
}
@MainActor func refuses<E: Error & Equatable>(_ expected: E, _ name: String, _ body: () async throws -> Void) async {
    do {
        try await body()
        check(false, name, "nothing was refused")
    } catch {
        check(error as? E == expected, name, "\(error)")
    }
}

guard CommandLine.arguments.count == 3 else { fatalError("usage: resource-delivery <server>|--offline <store-dir>") }
let server = CommandLine.arguments[1]
let store = ResourceStore(root: URL(fileURLWithPath: CommandLine.arguments[2]))
let index = try ResourceIndex(data: Data(contentsOf: FontLibrary.deliveryIndex))
let studio = FontStudio(projection: try FontCatalogProjection(
    data: Data(contentsOf: FontLibrary.directory.appendingPathComponent("catalog-projection.json"))), revision: "client-11")
let families = ["arvo", "gentium"]

/// The folders of this index's packs that are installed.
func installedFolders() -> [String: URL] {
    Dictionary(uniqueKeysWithValues: index.packs.compactMap { pack in
        store.installed(pack, provider: index.provider).map { (pack.id, $0.directory) }
    })
}
func currentCatalog() throws -> FontCatalog {
    let folders = installedFolders().map { (FontFamilyID($0.key), $0.value) }
    return try FontCatalog.bundled().adding(families: Dictionary(uniqueKeysWithValues: folders))
}

@MainActor func checkInstalled() throws {
    let catalog = try currentCatalog()
    check(catalog.linkedPacks.isEmpty && catalog.runtimeFamilies.count == 5 + families.count, "only the base and the loaded families are available")
    for id in families {
        guard case .runtime(let family, _) = catalog.lookup(.familyID(FontFamilyID(id))) else {
            check(false, "Swift-Fonts resolves \(id)")
            continue
        }
        check((try? family.faces.forEach { try catalog.verify($0) }) != nil, "Swift-Fonts verifies all \(family.faces.count) faces of \(id)")
    }
    let files = FontFileRoots(base: FontLibrary.directory, families: installedFolders())
    let faces = studio.verifiedFaces(files: files)
    check(families.allSatisfy { id in faces.faces.contains { $0.familyID == id } }, "Font Studio offers the loaded families")
    check(faces.unavailable["libertinus-serif/regular"] == .packNotLinked(pack: "serif"), "a family of the same pack that wasn't loaded stays unavailable")
    let resolver = FaceResolver(catalog: catalog)
    let face = try resolver.outlineFace(FaceRequest(.familyID("arvo"), weight: 700, size: 12))
    check(face.face.faceID == "arvo/bold", "Swift-Typography resolves the loaded face", face.face.faceID)
}

if server == "--offline" {
    try checkInstalled()
    // The digest a document stores leads to the bytes and back to the pack, without a location.
    let digest = index.pack("arvo")!.files[0].sha256
    check(store.file(sha256: digest)?.pack.pack.id == "arvo" && index.packs(containing: digest).map(\.id) == ["arvo"],
          "a stored digest finds its file and its pack")
} else {
    let base = URL(string: server)!, arvo = index.pack("arvo")!
    check(index.packs.count == 141 && index.packs.allSatisfy { $0.files.contains { $0.role == "notice" } }, "the index lists 141 families with their notices")
    if case .packNotLinked = try currentCatalog().lookup(.familyID("arvo")) {
        check(true, "before loading, the family is known and unavailable")
    } else {
        check(false, "before loading, the family is known and unavailable")
    }
    let first = arvo.files[0]
    await refuses(ResourceSourceError.notFound(first.path), "a file the server lacks is refused") {
        try await store.install(arvo, provider: index.provider, from: HTTPResourceSource(base: base.appendingPathComponent("missing")))
    }
    await refuses(ResourceSourceError.tooLarge(first.path), "a longer answer is cut off") {
        try await store.install(arvo, provider: index.provider, from: HTTPResourceSource(base: base.appendingPathComponent("long")))
    }
    await refuses(ResourceSourceError.status(302, first.path), "a redirect is not followed") {
        try await store.install(arvo, provider: index.provider, from: HTTPResourceSource(base: base.appendingPathComponent("redirect")))
    }
    do {
        try await store.install(arvo, provider: index.provider, from: HTTPResourceSource(base: base.appendingPathComponent("changed")))
        check(false, "changed bytes are refused")
    } catch ResourceStore.Failure.digestMismatch(let path, _, _) {
        check(path == first.path, "changed bytes are refused")
    }
    await refuses(ResourceSourceError.unreachable(first.path), "an unreachable server is reported") {
        try await store.install(arvo, provider: index.provider, from: HTTPResourceSource(base: URL(string: "http://127.0.0.1:9")!, timeout: 5))
    }
    check(store.installedPacks().isEmpty, "no failure left an installation behind")
    let source = try HTTPResourceSource(base: base)
    for id in families {
        let pack = index.pack(id)!
        let installed = try await store.install(pack, provider: index.provider, from: source)
        check(store.check(installed).isEmpty, "\(id): \(pack.files.count) files, \(pack.bytes) bytes installed")
    }
    try checkInstalled()
}
if failures > 0 { fatalError("\(failures) checks failed") }
