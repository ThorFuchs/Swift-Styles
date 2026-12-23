// SPDX-License-Identifier: Apache-2.0
// Synthetic bytes only; no network. Clients/12-ResourceDelivery loads real fonts from a local server.
import DocumentStyles
import Foundation
import ResourceDelivery
import Testing

private func sha(_ data: Data) -> String { SHA256Digest.hex(of: data) }

/// Serves bytes by digest and counts requests.
private actor MemorySource: ResourceSource {
    var content: [String: Data]
    private(set) var requests = 0
    let delay: Duration?
    init(_ files: [Data], delay: Duration? = nil) {
        content = Dictionary(files.map { (sha($0), $0) }) { a, _ in a }
        self.delay = delay
    }
    func replace(_ digest: String, with data: Data?) { content[digest] = data }
    func data(for file: ResourceFile) async throws -> Data {
        requests += 1
        if let delay { try await Task.sleep(for: delay) }
        guard let data = content[file.sha256] else { throw ResourceSourceError.notFound(file.path) }
        return data
    }
}

private struct Fixture {
    let font = Data("font bytes".utf8), license = Data("license text".utf8)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("delivery-\(UUID().uuidString)")
    var pack: ResourcePack { pack(font: font) }
    func pack(font: Data, version: String = "1") -> ResourcePack {
        ResourcePack(id: "demo", title: "Demo", group: "sans", version: version, license: "OFL-1.1", files: [
            ResourceFile(path: "demo/Demo Regular[wght].ttf", sha256: sha(font), bytes: font.count, role: "font"),
            ResourceFile(path: "demo/OFL.txt", sha256: sha(license), bytes: license.count, role: "notice"),
        ])
    }
    func leftovers() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(".staging").path)) ?? []
    }
}

@Test func anInstalledPackIsCompleteAndReopensOffline() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license]), store = ResourceStore(root: f.root)
    #expect(store.installed(f.pack, provider: "fonts") == nil && store.installedPacks().isEmpty)
    let (stream, continuation) = AsyncStream.makeStream(of: ResourceProgress.self)
    let installed = try await store.install(f.pack, provider: "fonts", from: source) { continuation.yield($0) }
    continuation.finish()
    var steps: [Int] = []
    for await step in stream { steps.append(step.completedBytes) }
    #expect(steps == [0, 10, 22] && f.pack.bytes == 22)
    #expect(try Data(contentsOf: installed.url(of: f.pack.files[0])) == f.font)
    #expect(store.check(installed).isEmpty && f.leftovers().isEmpty)
    // A new store on the same folder, and a second install, need no source.
    let reopened = ResourceStore(root: f.root)
    #expect(reopened.installed(f.pack, provider: "fonts") == installed && reopened.installedPacks() == [installed])
    #expect(reopened.installed(f.pack, provider: "other") == nil)
    try await reopened.install(f.pack, provider: "fonts", from: source)
    #expect(await source.requests == 2)
    try await reopened.remove(installed)
    #expect(store.installedPacks().isEmpty)
}

@Test func wrongMissingOrOversizedFilesInstallNothing() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license]), store = ResourceStore(root: f.root)
    let digest = sha(f.license), other = Data("LICENSE text".utf8)
    await source.replace(digest, with: other)
    await #expect(throws: ResourceStore.Failure.digestMismatch(path: "demo/OFL.txt", expected: digest, found: sha(other))) {
        try await store.install(f.pack, provider: "fonts", from: source)
    }
    await source.replace(digest, with: Data("longer license text".utf8))
    await #expect(throws: ResourceStore.Failure.sizeMismatch(path: "demo/OFL.txt", expected: 12, found: 19)) {
        try await store.install(f.pack, provider: "fonts", from: source)
    }
    await source.replace(digest, with: nil)
    await #expect(throws: ResourceSourceError.notFound("demo/OFL.txt")) {
        try await store.install(f.pack, provider: "fonts", from: source)
    }
    #expect(store.installedPacks().isEmpty && f.leftovers().isEmpty)
    // A failure is not remembered.
    await source.replace(digest, with: f.license)
    try await store.install(f.pack, provider: "fonts", from: source)
    #expect(store.installedPacks().count == 1)
}

@Test func damageIsFoundAndRepairedByInstallingAgain() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license]), store = ResourceStore(root: f.root)
    let installed = try await store.install(f.pack, provider: "fonts", from: source)
    try Data("other".utf8).write(to: installed.url(of: f.pack.files[0]))
    try FileManager.default.removeItem(at: installed.url(of: f.pack.files[1]))
    #expect(store.check(installed) == [.changed("demo/Demo Regular[wght].ttf"), .missing("demo/OFL.txt")])
    #expect(store.file(sha256: sha(f.font)) == nil)
    try await store.install(f.pack, provider: "fonts", from: source)
    #expect(store.check(installed).isEmpty)
}

@Test func anUpdateKeepsTheBytesOlderDocumentsName() async throws {
    let f = Fixture(), newer = Data("newer font".utf8)
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, newer, f.license]), store = ResourceStore(root: f.root)
    let old = try await store.install(f.pack, provider: "fonts", from: source)
    let next = f.pack(font: newer, version: "2")
    let new = try await store.install(next, provider: "fonts", from: source)
    #expect(old.directory != new.directory && store.installedPacks().count == 2)
    #expect(store.file(sha256: sha(f.font).uppercased())?.pack == old && store.file(sha256: sha(newer))?.data == newer)
    // The current index leads from a digest to its pack, and no longer to the old one.
    let index = try ResourceIndex(provider: "fonts", packs: [next])
    #expect(index.packs(containing: sha(newer)) == [next] && index.packs(containing: sha(f.font)).isEmpty)
    try await store.remove(old)
    #expect(store.installedPacks() == [new])
}

@Test func simultaneousInstallsShareOneDownloadAndCancellingLeavesNothing() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let slow = MemorySource([f.font, f.license], delay: .milliseconds(150)), store = ResourceStore(root: f.root)
    async let a = store.install(f.pack, provider: "fonts", from: slow)
    async let b = store.install(f.pack, provider: "fonts", from: slow)
    #expect(try await a == b)
    #expect(await slow.requests == 2)
    try await store.remove(try await a)
    let stuck = MemorySource([f.font, f.license], delay: .seconds(60))
    let task = Task { try await store.install(f.pack, provider: "fonts", from: stuck) }
    while await stuck.requests == 0 { try await Task.sleep(for: .milliseconds(5)) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(store.installedPacks().isEmpty && f.leftovers().isEmpty)
}

@Test func unsafeIndexesAreRefused() throws {
    let f = Fixture()
    func refused(_ change: (inout ResourcePack) -> Void) -> Bool {
        var pack = f.pack
        change(&pack)
        return (try? ResourceIndex(provider: "fonts", packs: [pack])) == nil
    }
    #expect(!refused { _ in })
    for path in ["../x", "/x", "a//b", "a/./b", "a\\b", "c:/x", "", "a/\u{0}"] { #expect(refused { $0.files[0].path = path }, "\(path)") }
    for id in ["", "..", ".hidden", "a/b", "ä"] { #expect(refused { $0.id = id }, "\(id)") }
    #expect(refused { $0.files[1].path = $0.files[0].path.uppercased() })
    #expect(refused { $0.files[0].sha256 = String(repeating: "g", count: 64) })
    #expect(refused { $0.files[0].bytes = 0 } && refused { $0.files[0].bytes = Int.max })
    #expect(refused { $0.license = " " } && refused { $0.files = [] })
    #expect(throws: ResourceIndex.Failure.invalidPack("demo", "duplicate id")) {
        try ResourceIndex(provider: "fonts", packs: [f.pack, f.pack])
    }
    #expect(throws: ResourceIndex.Failure.unsupportedFormat("resource-index/2")) {
        try ResourceIndex(data: Data(#"{"format":"resource-index/2","provider":"fonts","packs":[]}"#.utf8))
    }
    let index = try ResourceIndex(provider: "fonts", packs: [f.pack])
    #expect(try ResourceIndex(data: JSONEncoder().encode(index)) == index)
}

@Test func addressesAreFixedAndOnlySecureServersAreAccepted() throws {
    let f = Fixture()
    for base in ["http://example.org", "ftp://example.org", "https://user@example.org", "https://example.org/?q=1", "file:///tmp"] {
        #expect(throws: ResourceSourceError.insecureAddress, "\(base)") { try HTTPResourceSource(base: URL(string: base)!) }
    }
    for base in ["https://example.org/v1", "https://example.org/v1/"] {
        #expect(try HTTPResourceSource(base: URL(string: base)!).url(for: f.pack.files[0]).absoluteString
                == "https://example.org/v1/files/\(sha(f.font))/Demo%20Regular%5Bwght%5D.ttf")
    }
}

// MARK: ResourceLoader

@MainActor private func loader(_ f: Fixture, _ source: MemorySource?, packs: [ResourcePack]? = nil) throws -> ResourceLoader {
    ResourceLoader(index: try ResourceIndex(provider: "fonts", packs: packs ?? [f.pack]), store: ResourceStore(root: f.root), source: source)
}

@MainActor @Test func theLoaderLoadsOnlyOnRequestAndRemoves() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license]), model = try loader(f, source)
    #expect(model.state(of: "demo") == .notInstalled && model.state(of: "other") == nil && model.directories.isEmpty)
    #expect(await source.requests == 0)
    #expect(await model.load("demo"))
    guard case .installed(let installed) = model.state(of: "demo") else { Issue.record("not installed"); return }
    #expect(model.directories == ["demo": installed.directory])
    // A second window's model sees the same installation without a source.
    let offline = try loader(f, nil)
    #expect(offline.state(of: "demo") == .installed(installed))
    try await model.remove("demo")
    #expect(model.state(of: "demo") == .notInstalled && model.directories.isEmpty)
    offline.refresh()
    #expect(offline.state(of: "demo") == .notInstalled)
    #expect(await !offline.load("demo"))
    #expect(offline.state(of: "demo") == .failed(.noSource))
    #expect(await !model.load("other"))
}

@MainActor @Test func theLoaderReportsAProblemAndCanTryAgain() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font]), model = try loader(f, source)
    #expect(await !model.load("demo"))
    #expect(model.state(of: "demo") == .failed(.notOnServer))
    await source.replace(sha(f.license), with: Data("another text".utf8))
    #expect(await !model.load("demo"))
    #expect(model.state(of: "demo") == .failed(.mismatch) && f.leftovers().isEmpty)
    await source.replace(sha(f.license), with: f.license)
    #expect(await model.load("demo"))
}

@MainActor @Test func twoRequestsShareOneLoadAndCancellingLeavesNothing() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license], delay: .milliseconds(50)), model = try loader(f, source)
    async let first = model.load("demo")
    async let second = model.load("demo")
    #expect(await [first, second] == [true, true])
    #expect(await source.requests == 2)
    try await model.remove("demo")

    let slow = try loader(f, MemorySource([f.font, f.license], delay: .seconds(30)))
    let task = Task { await slow.load("demo") }
    while slow.state(of: "demo") == .notInstalled { await Task.yield() }
    #expect(slow.state(of: "demo") == .loading(ResourceProgress(completedBytes: 0, totalBytes: 22)))
    slow.cancel("demo")
    #expect(await !task.value)
    #expect(slow.state(of: "demo") == .notInstalled && f.leftovers().isEmpty)
}

@MainActor @Test func aDamagedInstallationIsReplacedAndSurvivesAFailure() async throws {
    let f = Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let source = MemorySource([f.font, f.license]), model = try loader(f, source)
    #expect(await model.load("demo"))
    let file = try #require(model.directories["demo"]).appendingPathComponent(f.pack.files[0].path)
    try Data("changed".utf8).write(to: file)
    await source.replace(sha(f.font), with: nil)
    #expect(await !model.load("demo"))
    #expect(model.state(of: "demo") == .failed(.notOnServer))
    await source.replace(sha(f.font), with: f.font)
    #expect(await model.load("demo"))
    #expect(try Data(contentsOf: file) == f.font)
}

@Test func everyProblemSaysWhatHappened() {
    #expect(ResourceLoadProblem(ResourceSourceError.unreachable("a")) == .offline)
    #expect(ResourceLoadProblem(ResourceSourceError.status(302, "a")) == .mismatch)
    #expect(ResourceLoadProblem(ResourceSourceError.status(503, "a")) == .server(status: 503))
    #expect(ResourceLoadProblem(ResourceStore.Failure.sizeMismatch(path: "a", expected: 1, found: 2)) == .mismatch)
    #expect(ResourceLoadProblem(CocoaError(.fileWriteOutOfSpace)) == .storageFull)
}
