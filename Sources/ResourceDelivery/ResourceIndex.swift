// SPDX-License-Identifier: Apache-2.0
import Foundation

/// One file of a pack, identified by its bytes.
public struct ResourceFile: Codable, Hashable, Sendable {
    /// Where the provider expects the file, relative to the pack's folder.
    public var path: String
    public var sha256: String
    public var bytes: Int
    /// What the file is for, such as `font`, `image` or `notice`.
    public var role: String

    public init(path: String, sha256: String, bytes: Int, role: String) {
        self.path = path
        self.sha256 = sha256
        self.bytes = bytes
        self.role = role
    }
}

/// The unit a person loads: one font family, one illustration series, one sticker pack.
public struct ResourcePack: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// The provider's own grouping, such as a font category.
    public var group: String?
    public var version: String
    public var license: String
    public var files: [ResourceFile]

    public init(id: String, title: String, group: String? = nil, version: String, license: String, files: [ResourceFile]) {
        self.id = id
        self.title = title
        self.group = group
        self.version = version
        self.license = license
        self.files = files
    }

    /// The installed size, to show before loading. A server may transfer less.
    public var bytes: Int { files.reduce(0) { $0 + $1.bytes } }

    /// Identifies the pack's exact content: paths and digests, independent of titles and order.
    public var contentDigest: String {
        let lines = files.map { "\($0.sha256) \($0.path)\n" }.sorted().joined()
        return Digest.hex(Data(lines.utf8))
    }

    func validate() throws(ResourceIndex.Failure) {
        guard ResourceIndex.isName(id) else { throw .invalidPack(id, "id") }
        guard !version.isEmpty, !license.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw .invalidPack(id, "version or license")
        }
        guard !files.isEmpty, files.count <= ResourceIndex.maximumFiles else { throw .invalidPack(id, "file count") }
        var seen = Set<String>()
        for file in files {
            guard ResourceIndex.isSafePath(file.path) else { throw .invalidPack(id, "path \(file.path)") }
            // Lowercased, because the volume may not tell cases apart.
            guard seen.insert(file.path.lowercased()).inserted else { throw .invalidPack(id, "duplicate path \(file.path)") }
            guard ResourceIndex.isDigest(file.sha256) else { throw .invalidPack(id, "digest of \(file.path)") }
            guard (1...ResourceIndex.maximumFileBytes).contains(file.bytes) else { throw .invalidPack(id, "size of \(file.path)") }
        }
    }
}

/// What a provider offers for loading (`resource-index/1`).
///
/// The index ships with the provider's package, so a host knows size, license and digests before it
/// contacts a server. It names no server: the host chooses the ``ResourceSource``.
public struct ResourceIndex: Codable, Hashable, Sendable {
    public static let format = "resource-index/1"
    static let maximumFiles = 10_000
    static let maximumFileBytes = 256 * 1024 * 1024

    public enum Failure: Error, Equatable, Sendable {
        case unreadable
        case unsupportedFormat(String)
        case invalidProvider(String)
        case invalidPack(String, String)
    }

    public private(set) var format: String
    public private(set) var provider: String
    public private(set) var catalogRevision: String?
    public private(set) var packs: [ResourcePack]

    public init(provider: String, catalogRevision: String? = nil, packs: [ResourcePack]) throws {
        format = Self.format
        self.provider = provider
        self.catalogRevision = catalogRevision
        self.packs = packs
        try validate()
    }

    /// Reads and checks an index. Unsafe paths, duplicate IDs and malformed digests are refused.
    public init(data: Data) throws {
        do { self = try JSONDecoder().decode(ResourceIndex.self, from: data) } catch { throw Failure.unreadable }
        try validate()
    }

    private func validate() throws(Failure) {
        guard format == Self.format else { throw .unsupportedFormat(format) }
        guard Self.isName(provider) else { throw .invalidProvider(provider) }
        var ids = Set<String>()
        for pack in packs {
            guard ids.insert(pack.id.lowercased()).inserted else { throw .invalidPack(pack.id, "duplicate id") }
            try pack.validate()
        }
    }

    public func pack(_ id: String) -> ResourcePack? { packs.first { $0.id == id } }

    /// The packs that hold a file with these bytes. This is how a stored digest leads to a pack.
    public func packs(containing sha256: String) -> [ResourcePack] {
        let digest = sha256.lowercased()
        return packs.filter { $0.files.contains { $0.sha256 == digest } }
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// One path component that is safe as a folder name on every platform.
    static func isName(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count) && value.first != "."
            && value.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
            }
    }

    static func isSafePath(_ path: String) -> Bool {
        guard (1...512).contains(path.utf8.count), !path.contains("\\"), !path.contains(":"),
              !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 })
        else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".."
        }
    }
}
