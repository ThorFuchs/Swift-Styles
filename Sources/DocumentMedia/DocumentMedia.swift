// SPDX-License-Identifier: Apache-2.0
// Motifs from optional offline providers such as Swift-Illustrations and Swift-Stickers.
//
// The contract, version 1 (additive fields are optional, so earlier manifests and stored references
// read unchanged):
// - A selection stores a `MediaReference`: provider ID and revision, motif ID, variant, and when chosen
//   through `select`, also collection, resource revision, catalogue revision and the file's SHA-256.
// - A provider lists `MediaItem`s with license, provenance, admission status, keywords, an
//   accessibility label and variants (file, digest, media type, role, size and bytes).
// - `MediaRegistry.resolve` explains every miss with its own `MediaAvailability` and keeps the stored
//   reference as it is. It never substitutes a motif and never downloads.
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
    /// The collection the motif was chosen from, such as a sticker collection or an edition.
    public var collection: String?
    /// The motif's own resource revision (for example `1` or `1.0.0`), apart from the provider revision.
    public var resourceRevision: String?
    /// The provider's catalogue revision at selection.
    public var catalogRevision: String?
    /// SHA-256 of the selected file. With it a different file under the same ID is reported, never shown.
    public var sha256: String?

    public init(provider: String, id: String, revision: String, variant: String? = nil, collection: String? = nil,
                resourceRevision: String? = nil, catalogRevision: String? = nil, sha256: String? = nil) {
        self.provider = provider
        self.id = id
        self.revision = revision
        self.variant = variant
        self.collection = collection
        self.resourceRevision = resourceRevision
        self.catalogRevision = catalogRevision
        self.sha256 = sha256
    }
}

/// Whether a motif may be offered and shown. A manifest without a status means `admitted`.
public enum MediaStatus: String, Codable, Hashable, Sendable, CaseIterable {
    /// Rights and review complete: offered in production pickers.
    case admitted
    /// Under review, for example a license check: shown only where the host allows candidates.
    case candidate
    /// Fixture or pilot content for tests.
    case testOnly
    /// Described in the catalogue, no file yet.
    case planned
}

/// One file of a motif.
public struct MediaVariant: Codable, Hashable, Sendable {
    public var name: String
    /// Path inside the provider's folder.
    public var file: String
    public var sha256: String
    /// For example `image/svg+xml` or `image/png`.
    public var mediaType: String
    /// `preview` or `original`; `nil` when the variant is not one of a pair.
    public var role: String?
    public var width: Int?
    public var height: Int?
    /// The file's size; a file of another size is refused before it is decoded.
    public var bytes: Int?

    public init(name: String, file: String, sha256: String, mediaType: String, role: String? = nil,
                width: Int? = nil, height: Int? = nil, bytes: Int? = nil) {
        self.name = name
        self.file = file
        self.sha256 = sha256
        self.mediaType = mediaType
        self.role = role
        self.width = width
        self.height = height
        self.bytes = bytes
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
    public var collection: String?
    /// The motif's resource revision.
    public var version: String?
    /// `nil` reads as `admitted`.
    public var status: MediaStatus?
    /// Search words beyond the title.
    public var keywords: [String]?
    /// What the motif shows, for VoiceOver and alternative text.
    public var accessibilityLabel: String?

    public init(id: String, title: String, license: String, provenance: String, variants: [MediaVariant],
                collection: String? = nil, version: String? = nil, status: MediaStatus? = nil,
                keywords: [String]? = nil, accessibilityLabel: String? = nil) {
        self.id = id
        self.title = title
        self.license = license
        self.provenance = provenance
        self.variants = variants
        self.collection = collection
        self.version = version
        self.status = status
        self.keywords = keywords
        self.accessibilityLabel = accessibilityLabel
    }

    public var admission: MediaStatus { status ?? .admitted }

    /// The variant a picker shows: the one marked `preview`, else the default.
    public var previewVariant: MediaVariant? { variants.first { $0.role == "preview" } ?? variants.first }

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
    /// The catalogue revision the provider was built from, if it has one.
    var catalogRevision: String? { get }
    /// Why a variant can't be read, for a provider that can tell a missing file from other bytes.
    func problem(_ item: MediaItem, _ variant: MediaVariant) -> MediaAvailability?
}

extension MediaProvider {
    public var catalogRevision: String? { nil }
    public func problem(_ item: MediaItem, _ variant: MediaVariant) -> MediaAvailability? { nil }
}

/// Whether a stored reference can be shown, and if not, why.
public enum MediaAvailability: Equatable, Sendable {
    case available
    /// The provider isn't installed. The reference stays as stored.
    case providerMissing
    /// The provider doesn't list the motif.
    case itemMissing
    case variantMissing(String)
    /// The file is missing or its bytes differ from the provider's recorded digest.
    case fileUnverified(String)
    /// The provider lists the motif in another collection than the stored one.
    case collectionMissing(String)
    /// The provider ships another resource revision of the motif than the stored one.
    case revisionUnavailable(stored: String, installed: String?)
    /// The provider's file differs from the one the document selected (`MediaReference.sha256`).
    case selectionChanged(expected: String, found: String)
    /// The motif isn't admitted for this host, for example a candidate under license review.
    case notAdmitted(MediaStatus)
    /// The bytes match but are not usable content, for example a PNG that doesn't decode.
    case invalidContent(String)
    /// The provider says the file isn't there.
    case fileMissing(String)
    /// The provider's file has other bytes than its manifest records.
    case digestMismatch(String)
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

/// One hit of a picker search.
public struct MediaSearchResult: Equatable, Sendable {
    public var provider: String
    public var item: MediaItem
    /// The reference a selection stores, pinned to the shown file.
    public var reference: MediaReference
}

/// The installed providers. Hosts register what they ship; none is required, and a pure model
/// client registers none. Nothing is cached: registering a provider later makes its motifs
/// available at once.
public struct MediaRegistry: Sendable {
    public private(set) var providers: [String: any MediaProvider] = [:]
    /// The statuses this host shows. Production pickers keep the default, `admitted` only.
    public var admitting: Set<MediaStatus>
    /// Files larger than this are refused before they are read into a picker or document.
    public var maximumBytes: Int
    /// The host's content check, for example decoding a PNG and comparing its size. Return the reason to refuse.
    public var validate: (@Sendable (MediaVariant, Data) -> String?)?

    public init(_ providers: [any MediaProvider] = [], admitting: Set<MediaStatus> = [.admitted],
                maximumBytes: Int = 64 << 20, validate: (@Sendable (MediaVariant, Data) -> String?)? = nil) {
        self.admitting = admitting
        self.maximumBytes = maximumBytes
        self.validate = validate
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

    /// The reference a picker stores for a motif: provider, ID and provider revision only.
    public func reference(provider: String, item: String, variant: String? = nil) -> MediaReference? {
        guard let source = providers[provider], let found = source.items.first(where: { $0.id == item }),
              found.variant(variant) != nil else { return nil }
        return MediaReference(provider: provider, id: item, revision: source.revision, variant: variant)
    }

    /// The reference a selection stores, pinned to the exact file: collection, resource and catalogue
    /// revision and the file's digest. Only motifs this host admits can be selected.
    public func select(provider: String, item: String, variant: String? = nil) -> MediaReference? {
        guard let source = providers[provider], let found = source.items.first(where: { $0.id == item }),
              admitting.contains(found.admission), let chosen = found.variant(variant) else { return nil }
        return MediaReference(provider: provider, id: item, revision: source.revision, variant: variant,
                              collection: found.collection, resourceRevision: found.version,
                              catalogRevision: source.catalogRevision, sha256: chosen.sha256)
    }

    /// Picker search over IDs, titles, keywords and collections, among the statuses this host admits.
    /// Works without reading any file.
    public func search(_ query: String = "", collection: String? = nil) -> [MediaSearchResult] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        return providers.keys.sorted().flatMap { key -> [MediaSearchResult] in
            let source = providers[key]!
            return source.items.compactMap { item in
                guard admitting.contains(item.admission), collection.map({ $0 == item.collection }) ?? true else { return nil }
                let text = ([item.id, item.title, item.collection ?? ""] + (item.keywords ?? [])).joined(separator: " ").lowercased()
                guard words.allSatisfy({ text.contains($0) }), let reference = select(provider: key, item: item.id) else { return nil }
                return MediaSearchResult(provider: key, item: item, reference: reference)
            }
        }
    }

    /// The preview a picker shows for a motif, resolved like a stored selection.
    public func preview(_ reference: MediaReference) -> MediaResolution {
        var shown = reference
        if let item = providers[reference.provider]?.items.first(where: { $0.id == reference.id }),
           let preview = item.previewVariant, preview.name != (reference.variant ?? item.variants.first?.name) {
            shown.variant = preview.name
            shown.sha256 = nil
        }
        return resolve(shown)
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
        if let collection = reference.collection, item.collection != collection {
            result.availability = .collectionMissing(collection)
            return result
        }
        if let stored = reference.resourceRevision, item.version != stored {
            result.availability = .revisionUnavailable(stored: stored, installed: item.version)
            return result
        }
        guard admitting.contains(item.admission) else {
            result.availability = .notAdmitted(item.admission)
            return result
        }
        guard let variant = item.variant(reference.variant) else {
            result.availability = .variantMissing(reference.variant ?? "default")
            return result
        }
        result.variant = variant
        if let expected = reference.sha256, expected.lowercased() != variant.sha256.lowercased() {
            result.availability = .selectionChanged(expected: expected, found: variant.sha256)
            return result
        }
        if let bytes = variant.bytes, bytes > maximumBytes {
            result.availability = .invalidContent("\(bytes) bytes, limit \(maximumBytes)")
            return result
        }
        guard let data = provider.data(item, variant) else {
            result.availability = provider.problem(item, variant) ?? .fileUnverified(variant.file)
            return result
        }
        if data.count > maximumBytes || variant.bytes.map({ $0 != data.count }) == true {
            result.availability = .invalidContent("\(data.count) bytes")
            return result
        }
        if let reason = validate?(variant, data) {
            result.availability = .invalidContent(reason)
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
        var catalogRevision: String?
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
    public let catalogRevision: String?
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
                  item.variants.allSatisfy({ !$0.file.contains("..") && !$0.file.hasPrefix("/") }),
                  Set(item.variants.map(\.name)).count == item.variants.count
            else { throw Failure.invalidItem(item.id) }
        }
        guard Set(manifest.items.map(\.id)).count == manifest.items.count else { throw Failure.invalidItem("duplicate ID") }
        self.directory = directory
        id = manifest.provider
        revision = manifest.revision
        catalogRevision = manifest.catalogRevision
        items = manifest.items
    }

    public func data(_ item: MediaItem, _ variant: MediaVariant) -> Data? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(variant.file)),
              SHA256Digest.hex(of: data) == variant.sha256.lowercased() else { return nil }
        return data
    }

    public func problem(_ item: MediaItem, _ variant: MediaVariant) -> MediaAvailability? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(variant.file)) else {
            return .fileMissing(variant.file)
        }
        return SHA256Digest.hex(of: data) == variant.sha256.lowercased() ? nil : .digestMismatch(variant.file)
    }
}
