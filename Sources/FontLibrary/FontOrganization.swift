import Foundation

/// A named group of faces. A face can be in several collections, and its font
/// file is stored once.
public struct FontCollection: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public let createdAt: Date
    /// The identifiers of the faces, in the order they were added.
    public var faceIDs: [String]

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), faceIDs: [String] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.faceIDs = faceIDs
    }
}

/// How a person organized the library: favorites, collections and when each
/// face was added.
///
/// ``FontLibraryIndex`` keeps it in `organization.json`, apart from the faces,
/// so `faces.json` keeps its format.
public struct FontOrganization: Equatable, Sendable {
    /// The identifiers of the favorite faces.
    public var favorites: Set<String>
    public var collections: [FontCollection]
    /// When each face was added, by identifier. Faces from before this was
    /// recorded are missing.
    public var addedAt: [String: Date]

    public init(favorites: Set<String> = [], collections: [FontCollection] = [], addedAt: [String: Date] = [:]) {
        self.favorites = favorites
        self.collections = collections
        self.addedAt = addedAt
    }

    /// Forgets faces that left the library. Collections stay, even empty.
    mutating func forget(_ ids: Set<String>) {
        favorites.subtract(ids)
        for id in ids { addedAt[id] = nil }
        for index in collections.indices { collections[index].faceIDs.removeAll { ids.contains($0) } }
    }
}

extension FontOrganization: Codable {
    private static let currentVersion = 1

    private enum CodingKeys: String, CodingKey {
        case formatVersion, favorites, collections, addedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .formatVersion)
        guard version == Self.currentVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .formatVersion, in: container, debugDescription: "Unknown format version \(version)")
        }
        self.init(
            favorites: try container.decode(Set<String>.self, forKey: .favorites),
            collections: try container.decode([FontCollection].self, forKey: .collections),
            addedAt: try container.decode([String: Date].self, forKey: .addedAt))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentVersion, forKey: .formatVersion)
        try container.encode(favorites.sorted(), forKey: .favorites)
        try container.encode(collections, forKey: .collections)
        try container.encode(addedAt, forKey: .addedAt)
    }
}

/// Why a change to the library's organization was refused.
public enum FontOrganizationError: Error, LocalizedError, Equatable, Sendable {
    case emptyName
    case unknownCollection

    public var errorDescription: String? {
        switch self {
        case .emptyName: "A collection needs a name."
        case .unknownCollection: "This collection no longer exists."
        }
    }
}

extension FontLibraryIndex {
    /// Whether a face is a favorite.
    public func isFavorite(_ face: FontFace) -> Bool { organization.favorites.contains(face.id) }

    /// The faces of a collection that are in the library, sorted by family
    /// and style.
    public func faces(in collection: FontCollection) -> [FontFace] {
        let ids = Set(collection.faceIDs)
        return faces.filter { ids.contains($0.id) }
    }

    /// Makes faces favorites or removes them from the favorites.
    public mutating func setFavorite(_ favorite: Bool, for faces: [FontFace]) throws {
        try organize { organization in
            for face in faces {
                if favorite { organization.favorites.insert(face.id) } else { organization.favorites.remove(face.id) }
            }
        }
    }

    /// Adds an empty collection.
    @discardableResult
    public mutating func createCollection(named name: String) throws -> FontCollection {
        let collection = FontCollection(name: try Self.collectionName(name))
        try organize { $0.collections.append(collection) }
        return collection
    }

    public mutating func renameCollection(_ id: UUID, to name: String) throws {
        let name = try Self.collectionName(name)
        try changeCollection(id) { $0.name = name }
    }

    /// Deletes a collection. Its fonts stay in the library.
    public mutating func deleteCollection(_ id: UUID) throws {
        try organize { $0.collections.removeAll { $0.id == id } }
    }

    /// Adds faces to a collection. Faces already in it stay where they are.
    public mutating func add(_ faces: [FontFace], toCollection id: UUID) throws {
        try changeCollection(id) { collection in
            for face in faces where !collection.faceIDs.contains(face.id) { collection.faceIDs.append(face.id) }
        }
    }

    /// Takes faces out of a collection. They stay in the library.
    public mutating func remove(_ faces: [FontFace], fromCollection id: UUID) throws {
        let ids = Set(faces.map(\.id))
        try changeCollection(id) { $0.faceIDs.removeAll { ids.contains($0) } }
    }

    /// Takes over faces and their organization from records an app kept
    /// elsewhere, such as in its own database.
    ///
    /// The font files must already be in ``store``. Faces whose file is
    /// missing or changed are left out, and faces the library already has are
    /// kept as they are. Favorites, collections and dates are merged, so a
    /// second call with the same records changes nothing.
    ///
    /// - Returns: The records that were left out.
    @discardableResult
    public mutating func adopt(_ records: [FontFace], organization other: FontOrganization) throws -> [FontFace] {
        var known = Set(faces.map(\.id))
        var added: [FontFace] = []
        var refused: [FontFace] = []
        var intact: [String: Bool] = [:]
        for face in records where !known.contains(face.id) {
            let key = "\(face.assetFileName)|\(face.assetSHA256)"
            let usable = intact[key] ?? !store.fontData(for: [face]).isEmpty
            intact[key] = usable
            guard usable else {
                refused.append(face)
                continue
            }
            known.insert(face.id)
            added.append(face)
        }

        var merged = organization
        merged.favorites.formUnion(other.favorites.intersection(known))
        merged.addedAt.merge(other.addedAt.filter { known.contains($0.key) }) { mine, _ in mine }
        for var collection in other.collections {
            collection.faceIDs.removeAll { !known.contains($0) }
            if let index = merged.collections.firstIndex(where: { $0.id == collection.id }) {
                let present = Set(merged.collections[index].faceIDs)
                merged.collections[index].faceIDs += collection.faceIDs.filter { !present.contains($0) }
            } else {
                merged.collections.append(collection)
            }
        }

        let all = Self.sorted(faces + added)
        // The organization first: an app that repeats this until `faces.json`
        // exists then never keeps the faces without their collections.
        if merged != organization {
            try save(merged)
            organization = merged
        }
        try save(all)
        faces = all
        return refused
    }

    private static func collectionName(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw FontOrganizationError.emptyName }
        return name
    }

    private mutating func changeCollection(_ id: UUID, _ change: (inout FontCollection) -> Void) throws {
        guard let index = organization.collections.firstIndex(where: { $0.id == id }) else {
            throw FontOrganizationError.unknownCollection
        }
        try organize { change(&$0.collections[index]) }
    }

    /// Changes the organization, in the file first.
    mutating func organize(_ change: (inout FontOrganization) -> Void) throws {
        var changed = organization
        change(&changed)
        guard changed != organization else { return }
        try save(changed)
        organization = changed
    }

    func save(_ organization: FontOrganization) throws {
        try write(organization, to: organizationURL)
    }
}
