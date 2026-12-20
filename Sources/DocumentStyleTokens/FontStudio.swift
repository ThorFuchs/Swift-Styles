// SPDX-License-Identifier: Apache-2.0
// Font Studio's model. “Discover” lists the provider's semantic catalog at one revision with each
// family's state. “Use” offers only faces whose bytes were verified: catalog files from a local
// provider checkout, and personal or downloaded files the person chose explicitly, with license and
// provenance. Every picker uses one selection: the document's faces plus this session's faces.
// Swift-Styles parses no font files and fetches nothing; the host reads files and passes bytes.
import DesignTokensCore
import DocumentStyles
import Foundation

/// The provider's catalog projection (`catalog-projection.json` in Swift-Fonts).
public struct FontCatalogProjection: Decodable, Equatable, Sendable {
    public struct Source: Decodable, Equatable, Sendable {
        public var path: String?
        public var commit: String?
    }

    public struct Face: Decodable, Equatable, Sendable {
        public var faceID: String
        public var path: String
        public var sha256: String
        public var faceIndex: Int
        public var postScriptName: String?
        public var weight: Int
        public var style: String
    }

    public struct Runtime: Decodable, Equatable, Sendable {
        public var license: String?
        public var version: String?
        public var faces: [Face]
    }

    public struct Family: Decodable, Equatable, Sendable {
        public var familyID: String
        public var selector: String
        public var displayName: String
        public var category: String?
        public var resourceKind: String?
        public var designStatus: String?
        /// `runtime` ships face files; `sourceOnly` has sources but no runtime files at this revision;
        /// `catalogOnly` is described but not provided. Other values are kept as they are.
        public var state: String
        public var runtime: Runtime?
    }

    public var schemaVersion: Int
    public var catalogRevision: String
    public var catalogSource: Source?
    public var families: [Family]

    /// Where the face files live, relative to the provider checkout.
    public static let fontsDirectory = "Sources/Fonts/Resources/Fonts/"
    public static let file = fontsDirectory + "catalog-projection.json"

    public init(data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
    }
}

/// One concrete face Font Studio can offer: identified by its bytes, never by its name.
public struct FontStudioFace: Equatable, Hashable, Sendable {
    public enum Origin: String, Equatable, Hashable, Sendable {
        /// From the provider catalog at a recorded revision.
        case catalog
        /// A file the person imported.
        case personal
        /// A file the person chose to download, for example from Google Fonts.
        case download
    }

    public var origin: Origin
    public var familyID: String
    public var familyName: String
    public var faceID: String
    /// Path of the file: relative to the provider checkout for catalog faces, the host's asset name otherwise.
    public var file: String
    public var sha256: String
    public var faceIndex: Int
    public var weight: Int
    public var style: String
    public var license: String
    /// Provider URL and revision, or where a personal or downloaded file came from.
    public var provenance: String

    public init(origin: Origin, familyID: String, familyName: String, faceID: String, file: String, sha256: String,
                faceIndex: Int, weight: Int, style: String, license: String, provenance: String) {
        self.origin = origin
        self.familyID = familyID
        self.familyName = familyName
        self.faceID = faceID
        self.file = file
        self.sha256 = sha256
        self.faceIndex = faceIndex
        self.weight = weight
        self.style = style
        self.license = license
        self.provenance = provenance
    }

    /// The resource binding a style project stores for this face.
    public func binding(provider: String, revision: String, catalogRevision: String?, generic: GenericFontFamily)
        -> FontResourceBinding
    {
        FontResourceBinding(
            provider: provider, revision: revision, catalogRevision: catalogRevision, familyID: familyID,
            familyName: familyName, faceID: faceID, faceIndex: faceIndex, file: file, sha256: sha256,
            weight: weight, style: style, generic: generic, license: license, alternates: nil)
    }
}

public struct FontStudio: Sendable {
    public enum Refusal: Error, Equatable, Sendable {
        /// Personal and downloaded faces need the person's explicit choice.
        case notChosen
        case missingLicense
        case missingProvenance
        case digestMismatch(expected: String, found: String)
        case invalidFace(String)
    }

    public struct Family: Equatable, Sendable {
        public var familyID: String
        public var selector: String
        public var name: String
        public var category: String?
        public var state: String
        /// Faces the catalog lists; only `runtime` families have any.
        public var faceCount: Int
    }

    public let projection: FontCatalogProjection
    public let provider: String
    /// The provider checkout's commit the projection was read from.
    public let revision: String

    public init(projection: FontCatalogProjection, provider: String = "https://github.com/ThorFuchs/Swift-Fonts",
                revision: String) {
        self.projection = projection
        self.provider = provider
        self.revision = revision
    }

    /// “Discover”: every catalog family with its state at this revision, filtered by name, category and state.
    public func discover(query: String = "", category: String? = nil, state: String? = nil) -> [Family] {
        let needle = query.lowercased()
        return projection.families.compactMap { family in
            guard needle.isEmpty || family.displayName.lowercased().contains(needle)
                    || family.familyID.contains(needle) || family.selector.contains(needle),
                  category.map({ $0 == family.category }) ?? true,
                  state.map({ $0 == family.state }) ?? true else { return nil }
            return Family(familyID: family.familyID, selector: family.selector, name: family.displayName,
                          category: family.category, state: family.state, faceCount: family.runtime?.faces.count ?? 0)
        }
    }

    /// Family counts by state, as the catalog states them.
    public var stateCounts: [String: Int] {
        projection.families.reduce(into: [:]) { $0[$1.state, default: 0] += 1 }
    }

    /// “Use”: the catalog faces whose files in a local provider checkout match their digests. A
    /// missing or different file is listed as refused with the reason; no face is offered by name.
    public func verifiedFaces(fontRoot: URL) -> (faces: [FontStudioFace], refused: [String: String]) {
        var faces: [FontStudioFace] = []
        var refused: [String: String] = [:]
        for family in projection.families where family.state == "runtime" {
            for face in family.runtime?.faces ?? [] {
                let file = FontCatalogProjection.fontsDirectory + face.path
                guard let data = try? Data(contentsOf: fontRoot.appendingPathComponent(file)) else {
                    refused[face.faceID] = "file missing"
                    continue
                }
                let digest = ResourceDigest.sha256(data)
                guard digest == face.sha256 else {
                    refused[face.faceID] = "digest \(digest.prefix(12)), catalog \(face.sha256.prefix(12))"
                    continue
                }
                faces.append(FontStudioFace(
                    origin: .catalog, familyID: family.familyID, familyName: family.displayName, faceID: face.faceID,
                    file: file, sha256: digest, faceIndex: face.faceIndex, weight: face.weight, style: face.style,
                    license: family.runtime?.license ?? "", provenance: "\(provider)@\(revision)"))
            }
        }
        return (faces, refused)
    }

    /// A personal or downloaded face, admitted only by explicit choice, with license, provenance and
    /// bytes that match the recorded digest. The host reads the names from the file; nothing is inferred.
    public static func admit(_ face: FontStudioFace, bytes: Data, chosen: Bool) throws(Refusal) -> FontStudioFace {
        guard face.origin != .catalog else { throw .invalidFace("catalog faces come from verifiedFaces") }
        guard chosen else { throw .notChosen }
        guard !face.license.trimmingCharacters(in: .whitespaces).isEmpty else { throw .missingLicense }
        guard !face.provenance.trimmingCharacters(in: .whitespaces).isEmpty else { throw .missingProvenance }
        guard !face.familyName.isEmpty, !face.faceID.isEmpty, face.faceIndex >= 0, (1...1000).contains(face.weight)
        else { throw .invalidFace(face.faceID) }
        let digest = ResourceDigest.sha256(bytes)
        guard digest == face.sha256.lowercased() else { throw .digestMismatch(expected: face.sha256, found: digest) }
        return face
    }
}

/// The faces every picker offers: the document's plus this session's, as one list.
public struct FontSelection: Equatable, Sendable {
    /// One resource. Faces with the same bytes and face index share it; every origin is kept.
    public struct Entry: Equatable, Sendable {
        public var face: FontStudioFace
        public var provenances: [String]
        public var inDocument: Bool
    }

    /// Faces that claim the same family, weight and style with different bytes. They are never
    /// merged or chosen by name; a picker must show them apart.
    public struct Conflict: Equatable, Sendable {
        public var familyName: String
        public var weight: Int
        public var style: String
        public var sha256: [String]
    }

    public enum Lookup: Equatable, Sendable {
        case face(FontStudioFace)
        case missing
        case ambiguous([FontStudioFace])
    }

    public var document: [FontStudioFace]
    public var session: [FontStudioFace]

    public init(document: [FontStudioFace] = [], session: [FontStudioFace] = []) {
        self.document = document
        self.session = session
    }

    public var entries: [Entry] {
        var result: [Entry] = []
        for (face, inDocument) in document.map({ ($0, true) }) + session.map({ ($0, false) }) {
            if let index = result.firstIndex(where: { $0.face.sha256 == face.sha256 && $0.face.faceIndex == face.faceIndex }) {
                if !result[index].provenances.contains(face.provenance) { result[index].provenances.append(face.provenance) }
                result[index].inDocument = result[index].inDocument || inDocument
            } else {
                result.append(Entry(face: face, provenances: [face.provenance], inDocument: inDocument))
            }
        }
        return result
    }

    public var conflicts: [Conflict] {
        let groups = Dictionary(grouping: entries.map(\.face)) { "\($0.familyName)\u{0}\($0.weight)\u{0}\($0.style)" }
        return groups.values.compactMap { faces in
            let digests = Set(faces.map(\.sha256))
            guard digests.count > 1, let first = faces.first else { return nil }
            return Conflict(familyName: first.familyName, weight: first.weight, style: first.style, sha256: digests.sorted())
        }.sorted { ($0.familyName, $0.weight, $0.style) < ($1.familyName, $1.weight, $1.style) }
    }

    /// A face by family name, weight and style. Different bytes under the same name are ambiguous.
    public func lookup(familyName: String, weight: Int, style: String) -> Lookup {
        var found: [FontStudioFace] = []
        for entry in entries where entry.face.familyName == familyName && entry.face.weight == weight && entry.face.style == style
            && !found.contains(where: { $0.sha256 == entry.face.sha256 }) {
            found.append(entry.face)
        }
        switch found.count {
        case 0: return .missing
        case 1: return .face(found[0])
        default: return .ambiguous(found)
        }
    }

    /// The faces a compiled project needs that this selection does not hold with the bound bytes.
    public func missing(in project: CompiledStyleProject) -> [String] {
        let held = Set(entries.map { "\($0.face.sha256):\($0.face.faceIndex)" })
        return project.boundFaces.compactMap { selector, binding in
            held.contains("\(binding.sha256):\(binding.faceIndex)") ? nil : "\(selector) (\(binding.faceID))"
        }
    }
}

extension FontStudioFace {
    /// The face a stored binding names, as the pickers list it next to this session's faces.
    public init(binding: FontResourceBinding) {
        self.init(origin: .catalog, familyID: binding.familyID, familyName: binding.familyName, faceID: binding.faceID,
                  file: binding.file, sha256: binding.sha256, faceIndex: binding.faceIndex, weight: binding.weight,
                  style: binding.style, license: binding.license, provenance: "\(binding.provider)@\(binding.revision)")
    }
}

extension StyleProjectSources {
    /// The font bindings of the resources document by selector, as stored.
    public var fontBindings: [String: FontResourceBinding] {
        var result: [String: FontResourceBinding] = [:]
        for (selector, value) in resources["fonts"]?.objectValue ?? [:] {
            guard let data = try? JSONEncoder().encode(value),
                  let binding = try? JSONDecoder().decode(FontResourceBinding.self, from: data) else { continue }
            result[selector] = binding
        }
        return result
    }
}

extension FontSelection {
    /// The union every picker offers: the faces a project binds plus the session's faces.
    public init(project sources: StyleProjectSources, session: [FontStudioFace]) {
        self.init(document: sources.fontBindings.sorted { $0.key < $1.key }.map { FontStudioFace(binding: $0.value) },
                  session: session)
    }
}
