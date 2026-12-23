// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A pack in the store, with everything needed to use it offline.
public struct InstalledPack: Hashable, Sendable {
    public var provider: String
    public var pack: ResourcePack
    /// The folder the pack's file paths are relative to.
    public var directory: URL

    public func url(of file: ResourceFile) -> URL { directory.appendingPathComponent(file.path) }
}

/// How far an installation is. Counts verified bytes, file by file.
public struct ResourceProgress: Equatable, Sendable {
    public var completedBytes: Int
    public var totalBytes: Int

    public init(completedBytes: Int, totalBytes: Int) {
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
    }
}

/// The host's local folder of loaded packs.
///
/// Reading never uses the network. A pack appears only when every file has arrived and matches its
/// digest; a failed or cancelled installation leaves nothing behind. Every content version of a pack
/// has its own folder, so a document that names older bytes still finds them after an update.
public actor ResourceStore {
    public enum Failure: Error, Equatable, Sendable {
        case sizeMismatch(path: String, expected: Int, found: Int)
        case digestMismatch(path: String, expected: String, found: String)
        /// The pack or provider name can't be stored safely.
        case invalidPack(String)
    }

    /// What ``check(_:)`` found wrong with an installed file.
    public enum Damage: Equatable, Sendable {
        case missing(String)
        case changed(String)
    }

    private struct Receipt: Codable {
        var format: String
        var provider: String
        var pack: ResourcePack
    }

    private static let receiptFormat = "resource-receipt/1"
    private static let receiptName = "receipt.json"
    private static let filesName = "files"
    private static let stagingName = ".staging"

    public nonisolated let root: URL
    private var running: [String: Task<InstalledPack, any Error>] = [:]

    /// A store in `root`, which is created when first needed.
    public init(root: URL) { self.root = root }

    // MARK: Reading

    /// The installed pack with exactly this content, or `nil`.
    public nonisolated func installed(_ pack: ResourcePack, provider: String) -> InstalledPack? {
        guard ResourceIndex.isName(provider), ResourceIndex.isName(pack.id) else { return nil }
        return read(folder(provider, pack.id, pack.contentDigest))
    }

    /// Every installed pack, in all installed versions, ordered by provider, ID and content digest.
    public nonisolated func installedPacks() -> [InstalledPack] {
        children(root).flatMap(children).flatMap(children).compactMap(read)
    }

    /// Finds installed bytes by digest, in any pack and version, and checks them. This serves stored
    /// references whose file the current catalogue no longer lists.
    public nonisolated func file(sha256: String) -> (pack: InstalledPack, file: ResourceFile, data: Data)? {
        let digest = sha256.lowercased()
        for installed in installedPacks() {
            for file in installed.pack.files where file.sha256 == digest {
                if let data = try? Data(contentsOf: installed.url(of: file)), Digest.hex(data) == digest {
                    return (installed, file, data)
                }
            }
        }
        return nil
    }

    /// Reads every file again. An empty result means the installation is intact.
    public nonisolated func check(_ installed: InstalledPack) -> [Damage] {
        installed.pack.files.compactMap { file in
            guard let data = try? Data(contentsOf: installed.url(of: file)) else { return .missing(file.path) }
            return Digest.hex(data) == file.sha256 ? nil : .changed(file.path)
        }
    }

    // MARK: Changing

    /// Loads a pack from `source` and installs it as a whole.
    ///
    /// Call this only when a person asked for the pack; show ``ResourcePack/bytes`` and the license
    /// before. An intact installation is returned without contacting the source, a damaged one is
    /// replaced. Two calls for the same content share one download; the first call's source and
    /// progress are used, and cancelling either call cancels it.
    @discardableResult
    public func install(_ pack: ResourcePack, provider: String, from source: any ResourceSource,
                        progress: (@Sendable (ResourceProgress) -> Void)? = nil) async throws -> InstalledPack {
        guard ResourceIndex.isName(provider), (try? pack.validate()) != nil else { throw Failure.invalidPack(pack.id) }
        let target = folder(provider, pack.id, pack.contentDigest)
        let key = target.path
        let task: Task<InstalledPack, any Error>
        if let current = running[key] {
            task = current
        } else {
            task = Task.detached { [self] in
                let result: Result<InstalledPack, any Error>
                do {
                    result = .success(try await load(pack, provider: provider, from: source, into: target, progress: progress))
                } catch {
                    result = .failure(error)
                }
                // Before anyone sees the result, so that a later call never joins a finished one.
                await finished(key)
                return try result.get()
            }
            running[key] = task
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func finished(_ key: String) { running[key] = nil }

    /// Deletes one installed version of a pack. Documents that use it keep their references.
    public func remove(_ installed: InstalledPack) throws {
        let target = folder(installed.provider, installed.pack.id, installed.pack.contentDigest)
        guard ResourceIndex.isName(installed.provider), ResourceIndex.isName(installed.pack.id) else {
            throw Failure.invalidPack(installed.pack.id)
        }
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    // MARK: Files

    private nonisolated func load(_ pack: ResourcePack, provider: String, from source: any ResourceSource, into target: URL,
                                  progress: (@Sendable (ResourceProgress) -> Void)?) async throws -> InstalledPack {
        if let present = read(target), check(present).isEmpty { return present }
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        #if canImport(Darwin)
        // Loaded files can be fetched again, so they don't belong in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try? folder.setResourceValues(values)
        #endif
        let staging = root.appendingPathComponent(Self.stagingName).appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: staging) }
        let content = staging.appendingPathComponent(Self.filesName)
        var completed = 0
        progress?(ResourceProgress(completedBytes: 0, totalBytes: pack.bytes))
        for file in pack.files {
            try Task.checkCancellation()
            let data = try await source.data(for: file)
            guard data.count == file.bytes else {
                throw Failure.sizeMismatch(path: file.path, expected: file.bytes, found: data.count)
            }
            let found = Digest.hex(data)
            guard found == file.sha256 else {
                throw Failure.digestMismatch(path: file.path, expected: file.sha256, found: found)
            }
            let url = content.appendingPathComponent(file.path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            completed += data.count
            progress?(ResourceProgress(completedBytes: completed, totalBytes: pack.bytes))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(Receipt(format: Self.receiptFormat, provider: provider, pack: pack))
            .write(to: staging.appendingPathComponent(Self.receiptName))
        try Task.checkCancellation()
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: target.path) {
            // Another process may have finished first; otherwise what is there is damaged.
            if let present = read(target), check(present).isEmpty { return present }
            try files.removeItem(at: target)
        }
        try files.moveItem(at: staging, to: target)
        return InstalledPack(provider: provider, pack: pack, directory: target.appendingPathComponent(Self.filesName))
    }

    private nonisolated func folder(_ provider: String, _ id: String, _ digest: String) -> URL {
        root.appendingPathComponent(provider).appendingPathComponent(id).appendingPathComponent(digest)
    }

    /// The pack a version folder holds, if its receipt belongs to that folder.
    private nonisolated func read(_ folder: URL) -> InstalledPack? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.receiptName)),
              let receipt = try? JSONDecoder().decode(Receipt.self, from: data), receipt.format == Self.receiptFormat,
              (try? receipt.pack.validate()) != nil, receipt.pack.contentDigest == folder.lastPathComponent
        else { return nil }
        return InstalledPack(provider: receipt.provider, pack: receipt.pack,
                             directory: folder.appendingPathComponent(Self.filesName))
    }

    private nonisolated func children(_ folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { ResourceIndex.isName($0) }.sorted().map { folder.appendingPathComponent($0) }
    }
}
