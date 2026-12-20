// SPDX-License-Identifier: Apache-2.0
// Motifs from optional offline providers such as Swift-Illustrations and Swift-Stickers.
//
// A motif is document content. A document stores a `MediaReference`; the style never names,
// replaces or recolors one. Without the provider the reference is kept exactly as stored and
// reported as unavailable, so opening and saving a document never loses it.
import DocumentStyles
import Foundation

/// What a document stores for one motif.
public struct MediaReference: Codable, Hashable, Sendable {
    /// The provider's stable ID, such as `swift-stickers`.
    public var provider: String
    /// The motif's ID inside the provider.
    public var id: String
    /// The provider revision the motif was chosen at.
    public var revision: String
    /// The variant, such as `color` or `outline`; `nil` is the provider's default.
    public var variant: String?

    public init(provider: String, id: String, revision: String, variant: String? = nil) {
        self.provider = provider
        self.id = id
        self.revision = revision
        self.variant = variant
    }
}

/// One file of a motif.
public struct MediaVariant: Codable, Hashable, Sendable {
    public var name: String
    /// Path inside the provider's folder.
    public var file: String
    public var sha256: String
    /// For example `image/svg+xml` or `image/png`.
    public var mediaType: String

    public init(name: String, file: String, sha256: String, mediaType: String) {
        self.name = name
        self.file = file
        self.sha256 = sha256
        self.mediaType = mediaType
    }
}

/// A motif as a provider lists it.
public struct MediaItem: Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var license: String
    public var provenance: String
    /// The first variant is the default.
    public var variants: [MediaVariant]

    public init(id: String, title: String, license: String, provenance: String, variants: [MediaVariant]) {
        self.id = id
        self.title = title
        self.license = license
        self.provenance = provenance
        self.variants = variants
    }

    public func variant(_ name: String?) -> MediaVariant? {
        guard let name else { return variants.first }
        return variants.first { $0.name == name }
    }
}

/// A source of motifs that works offline.
public protocol MediaProvider: Sendable {
    var id: String { get }
    var revision: String { get }
    var items: [MediaItem] { get }
    /// The bytes of a variant, checked against its digest; `nil` when missing or different.
    func data(_ item: MediaItem, _ variant: MediaVariant) -> Data?
}

/// Whether a stored reference can be shown, and if not, why.
public enum MediaAvailability: Equatable, Sendable {
    case available
    /// The provider isn't installed. The reference stays as stored.
    case providerMissing
    /// The provider doesn't list the motif.
    case itemMissing
    case variantMissing(String)
    /// The file is missing or its bytes differ from the recorded digest.
    case fileUnverified(String)
}

/// A stored reference with what the installed providers can say about it.
public struct MediaResolution: Equatable, Sendable {
    /// Exactly as the document stores it, whatever the availability.
    public var reference: MediaReference
    public var availability: MediaAvailability
    public var item: MediaItem?
    public var variant: MediaVariant?
    /// The provider's revision when it differs from the stored one. The motif is shown; the
    /// reference keeps the revision it was chosen at until the person picks it again.
    public var installedRevision: String?
    /// The bytes as the provider ships them: never recolored or replaced by a style.
    public var data: Data?
}

/// The installed providers. Hosts register what they ship; none is required.
public struct MediaRegistry: Sendable {
    public private(set) var providers: [String: any MediaProvider] = [:]

    public init(_ providers: [any MediaProvider] = []) {
        for provider in providers { self.providers[provider.id] = provider }
    }

    public mutating func register(_ provider: any MediaProvider) { providers[provider.id] = provider }

    /// Every motif of every installed provider, for a picker. Previews are the default variants.
    public var catalog: [(provider: String, revision: String, item: MediaItem)] {
        providers.keys.sorted().flatMap { key in
            let provider = providers[key]!
            return provider.items.map { (provider.id, provider.revision, $0) }
        }
    }

    /// The reference a picker stores for a motif.
    public func reference(provider: String, item: String, variant: String? = nil) -> MediaReference? {
        guard let source = providers[provider], let found = source.items.first(where: { $0.id == item }),
              found.variant(variant) != nil else { return nil }
        return MediaReference(provider: provider, id: item, revision: source.revision, variant: variant)
    }

    public func resolve(_ reference: MediaReference) -> MediaResolution {
        var result = MediaResolution(reference: reference, availability: .providerMissing)
        guard let provider = providers[reference.provider] else { return result }
        if provider.revision != reference.revision { result.installedRevision = provider.revision }
        guard let item = provider.items.first(where: { $0.id == reference.id }) else {
            result.availability = .itemMissing
            return result
        }
        result.item = item
        guard let variant = item.variant(reference.variant) else {
            result.availability = .variantMissing(reference.variant ?? "default")
            return result
        }
        result.variant = variant
        guard let data = provider.data(item, variant) else {
            result.availability = .fileUnverified(variant.file)
            return result
        }
        result.data = data
        result.availability = .available
        return result
    }
}

/// A provider read from a folder: `media-provider.json` plus the files it names.
///
/// The manifest names the provider ID and revision and lists every motif with its license,
/// provenance and variants. Files are read when asked for and checked against their digest.
public struct OfflineMediaProvider: MediaProvider {
    public static let manifestName = "media-provider.json"
    public static let format = "swift-styles.media-provider/1"

    struct Manifest: Codable {
        var format: String
        var provider: String
        var revision: String
        var items: [MediaItem]
    }

    public enum Failure: Error, Equatable, Sendable {
        case unreadable(String)
        case invalidFormat(String)
        case invalidItem(String)
    }

    public let directory: URL
    public let id: String
    public let revision: String
    public let items: [MediaItem]

    public init(directory: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: directory.appendingPathComponent(Self.manifestName)) } catch {
            throw Failure.unreadable(Self.manifestName)
        }
        let manifest: Manifest
        do { manifest = try JSONDecoder().decode(Manifest.self, from: data) } catch { throw Failure.unreadable("\(error)") }
        guard manifest.format == Self.format else { throw Failure.invalidFormat(manifest.format) }
        for item in manifest.items {
            guard !item.id.isEmpty, !item.variants.isEmpty, !item.license.isEmpty, !item.provenance.isEmpty,
                  item.variants.allSatisfy({ !$0.file.contains("..") && !$0.file.hasPrefix("/") })
            else { throw Failure.invalidItem(item.id) }
        }
        guard Set(manifest.items.map(\.id)).count == manifest.items.count else { throw Failure.invalidItem("duplicate ID") }
        self.directory = directory
        id = manifest.provider
        revision = manifest.revision
        items = manifest.items
    }

    public func data(_ item: MediaItem, _ variant: MediaVariant) -> Data? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(variant.file)),
              SHA256Digest.hex(of: data) == variant.sha256.lowercased() else { return nil }
        return data
    }
}
