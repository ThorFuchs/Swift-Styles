// SPDX-License-Identifier: Apache-2.0
// Editing, saving and reopening a style project. The three source documents are kept as
// JSON trees: an edit replaces one `$value` or one field in place, so descriptions,
// extensions and fields this version does not know survive a save. Opening reads local
// files only; nothing is fetched.
import DesignTokensCore
import DocumentStyles
import Foundation
import Paint

/// The three source documents of a style project.
public struct StyleProjectSources: Equatable, Sendable {
    public static let resolverFile = "tokens.resolver.json"
    public static let resourcesFile = "resources.json"
    public static let stylesFile = "styles.json"
    public static let manifestFile = "project.json"

    public var resolver: JSONValue
    public var resources: JSONValue
    public var styles: JSONValue

    public init(resolver: JSONValue, resources: JSONValue, styles: JSONValue) {
        self.resolver = resolver
        self.resources = resources
        self.styles = styles
    }

    public init(resolver: Data, resources: Data, styles: Data) throws {
        try self.init(resolver: JSONValue(data: resolver), resources: JSONValue(data: resources), styles: JSONValue(data: styles))
    }

    /// Decodes the typed documents and compiles them.
    public func compile(
        overrides: DocumentStyleOverrides = .init(), revision: Int = 0,
        catalogFileSHA256: String? = PaintCatalogFile.bundledSHA256(), identity: StyleThemeIdentity? = nil
    ) throws -> CompiledStyleProject {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let resources = try decoder.decode(StyleResourceBindings.self, from: encoder.encode(self.resources))
        let sheet = try decoder.decode(StyleSheetDocument.self, from: encoder.encode(styles))
        return try CompiledStyleProject.compile(
            resolver: DTCGResolver(document: resolver), resources: resources, sheet: sheet, overrides: overrides,
            revision: revision, catalogFileSHA256: catalogFileSHA256, identity: identity)
    }

    static func encoded(_ value: JSONValue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value) + Data("\n".utf8)
    }
}

public enum StyleProjectError: Error, Equatable, Sendable {
    case tokenNotFound(String)
    case notATypography(String)
    case paintNotFound(String)
    case nothingToUndo
    case nothingToRedo
    case revisionConflict(expected: Int, found: Int)
    case damaged(String)
}

extension JSONValue {
    /// Replaces or adds the member at the object path `keys`; every other member stays as it is.
    public mutating func set(_ keys: [String], to newValue: JSONValue) throws {
        try set(keys[...], to: newValue)
    }

    mutating func set(_ keys: ArraySlice<String>, to newValue: JSONValue) throws {
        guard let first = keys.first else {
            self = newValue
            return
        }
        guard case .object(var members) = self else {
            throw StyleProjectError.tokenNotFound(keys.joined(separator: "."))
        }
        guard var child = members[first] ?? (keys.count == 1 ? .null : nil) else {
            throw StyleProjectError.tokenNotFound(keys.joined(separator: "."))
        }
        try child.set(keys.dropFirst(), to: newValue)
        members[first] = child
        self = .object(members)
    }

    func value(at keys: ArraySlice<String>) -> JSONValue? {
        guard let first = keys.first else { return self }
        return self[first]?.value(at: keys.dropFirst())
    }
}

/// A draft of one document's style project: edits, undo and a compile at any point. Each
/// window or document holds its own draft; editing one never changes another.
public struct StyleProjectDraft: Sendable {
    public private(set) var sources: StyleProjectSources
    /// The revision the draft was opened at; saving checks it.
    public let baseRevision: Int
    private var history: [StyleProjectSources] = []
    private var future: [StyleProjectSources] = []

    public init(sources: StyleProjectSources, baseRevision: Int = 0) {
        self.sources = sources
        self.baseRevision = baseRevision
    }

    public var canUndo: Bool { !history.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var hasChanges: Bool { !history.isEmpty }

    /// Runs one edit on a copy. Only an edit that succeeds is recorded; it clears what undo took back.
    private mutating func record(_ change: (inout StyleProjectSources) throws -> Void) throws {
        var next = sources
        try change(&next)
        history.append(sources)
        future.removeAll()
        sources = next
    }

    /// Edits the style document as one undo step. An edit that changes nothing is not recorded.
    mutating func editStyles(_ change: (inout JSONValue) throws -> Void) throws {
        var styles = sources.styles
        try change(&styles)
        guard styles != sources.styles else { return }
        try record { $0.styles = styles }
    }

    /// Where a token is defined: a set source, or a context of a modifier.
    private func locations(of path: TokenPath, context: (modifier: String, name: String)?) -> [[String]] {
        var candidates: [[String]] = []
        if let context {
            let count = sources.resolver["modifiers"]?[context.modifier]?["contexts"]?[context.name]?.arrayValue?.count ?? 0
            candidates = (0..<count).map { ["modifiers", context.modifier, "contexts", context.name, "\($0)"] }
        } else {
            for (set, entry) in (sources.resolver["sets"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
                let count = entry["sources"]?.arrayValue?.count ?? 0
                candidates += (0..<count).map { ["sets", set, "sources", "\($0)"] }
            }
        }
        return candidates.filter { base in
            Self.navigate(sources.resolver, base + path.components)?["$value"] != nil
        }.map { $0 + path.components }
    }

    private static func navigate(_ value: JSONValue, _ keys: [String]) -> JSONValue? {
        var current: JSONValue? = value
        for key in keys {
            if let index = Int(key), let array = current?.arrayValue {
                current = index < array.count ? array[index] : nil
            } else {
                current = current?[key]
            }
        }
        return current
    }

    private static func replace(_ value: inout JSONValue, _ keys: [String], with newValue: JSONValue) throws {
        guard let first = keys.first else {
            value = newValue
            return
        }
        let rest = Array(keys.dropFirst())
        switch value {
        case .array(var items):
            guard let index = Int(first), index < items.count else { throw StyleProjectError.tokenNotFound(first) }
            try replace(&items[index], rest, with: newValue)
            value = .array(items)
        case .object(var members):
            guard var child = members[first] else { throw StyleProjectError.tokenNotFound(first) }
            try replace(&child, rest, with: newValue)
            members[first] = child
            value = .object(members)
        default:
            throw StyleProjectError.tokenNotFound(first)
        }
    }

    /// Sets a token's `$value`. `context` names a modifier context such as `("mode", "dark")`;
    /// without it the token is edited in the base sets. Its `$type` and metadata stay.
    public mutating func setToken(_ path: TokenPath, context: (modifier: String, name: String)? = nil,
                                  value: JSONValue) throws {
        guard let location = locations(of: path, context: context).last else {
            throw StyleProjectError.tokenNotFound(path.description)
        }
        try record { try Self.replace(&$0.resolver, location + ["$value"], with: value) }
    }

    /// Sets one member of a `typography` token, such as `fontSize`.
    public mutating func setTypography(_ path: TokenPath, _ member: String, value: JSONValue,
                                       context: (modifier: String, name: String)? = nil) throws {
        guard let location = locations(of: path, context: context).last else {
            throw StyleProjectError.tokenNotFound(path.description)
        }
        guard Self.navigate(sources.resolver, location + ["$value", member]) != nil else {
            throw StyleProjectError.notATypography(path.description)
        }
        try record { try Self.replace(&$0.resolver, location + ["$value", member], with: value) }
    }

    /// Points a paint binding at another tile of the catalog; ID and key change together.
    public mutating func setTile(_ binding: String, pattern idOrKey: String, catalog: TileCatalog? = nil) throws {
        guard sources.resources["paints"]?[binding] != nil else { throw StyleProjectError.paintNotFound(binding) }
        let pattern = try (catalog ?? TileCatalog.bundled()).pattern(idOrKey)
        try record {
            try $0.resources.set(["paints", binding, "pattern"][...], to: .string(pattern.id))
            try $0.resources.set(["paints", binding, "key"][...], to: .string(pattern.key))
        }
    }

    /// Binds one channel of a tile to a color token, or removes the binding with `nil`. The compile
    /// checks the token; a channel the pattern does not use is kept and reported as unused.
    public mutating func setTileChannel(_ binding: String, channel: String, token: TokenPath?) throws {
        guard SurfaceStudio.channelNames.contains(channel) else { throw StyleProjectError.tokenNotFound(channel) }
        try editPaint(binding) { paint in
            var channels = paint["channels"]?.objectValue ?? [:]
            channels[channel] = token.map { .string($0.description) }
            paint["channels"] = .object(channels)
        }
    }

    /// Sets anchor, phase and rotation in Paint's convention. Zero values are removed, so a reset
    /// leaves the file as it was before the first placement.
    public mutating func setTilePlacement(_ binding: String, _ placement: TilePlacement) throws {
        let values = [("anchorX", placement.anchorX), ("anchorY", placement.anchorY), ("phaseX", placement.phaseX),
                      ("phaseY", placement.phaseY), ("rotation", placement.rotation)]
        for (name, value) in values where !value.isFinite { throw TilePlacement.Invalid.notFinite(name) }
        try editPaint(binding) { paint in
            for (name, value) in values { paint[name] = value == 0 ? nil : .number(value) }
        }
    }

    /// Adds or replaces the font binding of a selector. Saving a session's faces into the document is
    /// this explicit step; nothing is adopted by opening or previewing.
    public mutating func setFontBinding(_ selector: String, _ binding: FontResourceBinding) throws {
        let value = try JSONValue(data: JSONEncoder().encode(binding))
        try record {
            var fonts = $0.resources["fonts"]?.objectValue ?? [:]
            fonts[selector] = value
            try $0.resources.set(["fonts"][...], to: .object(fonts))
        }
    }

    /// Adds or replaces an entry of a resource table that ``StyleSheetDocument/extendedFormat`` knows.
    mutating func setResource(_ table: String, _ selector: String, _ binding: some Encodable) throws {
        let value = try JSONValue(data: JSONEncoder().encode(binding))
        try record {
            var entries = $0.resources[table]?.objectValue ?? [:]
            entries[selector] = value
            try $0.resources.set([table][...], to: .object(entries))
            try $0.styles.set(["format"], to: .string(StyleSheetDocument.extendedFormat))
        }
    }

    /// Sets the cell size tokens. Without `height` the cell is square.
    public mutating func setTileCell(_ binding: String, width: TokenPath, height: TokenPath?) throws {
        try editPaint(binding) { paint in
            paint["cell"] = .string(width.description)
            paint["cellHeight"] = height.map { .string($0.description) }
        }
    }

    private mutating func editPaint(_ binding: String, _ change: (inout [String: JSONValue]) -> Void) throws {
        guard case .object(var paint)? = sources.resources["paints"]?[binding] else {
            throw StyleProjectError.paintNotFound(binding)
        }
        change(&paint)
        try record { try $0.resources.set(["paints", binding][...], to: .object(paint)) }
    }

    /// Takes back the last edit.
    public mutating func undo() throws {
        guard let previous = history.popLast() else { throw StyleProjectError.nothingToUndo }
        future.append(sources)
        sources = previous
    }

    /// Makes the last undone edit again. A new edit after an undo drops what could be redone.
    public mutating func redo() throws {
        guard let next = future.popLast() else { throw StyleProjectError.nothingToRedo }
        history.append(sources)
        sources = next
    }
}

/// A style project stored as a folder of JSON files and a manifest with revision and digests.
public struct StyleProjectStore: Sendable {
    public struct Manifest: Codable, Equatable, Sendable {
        public var format: String
        public var revision: Int
        /// File name → SHA-256 of its bytes.
        public var files: [String: String]
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Creates a project folder from source files, at revision 0. The originals are copied, not
    /// moved or rewritten.
    public static func create(at directory: URL, resolver: URL, resources: URL, styles: URL) throws -> StyleProjectStore {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var files: [String: String] = [:]
        for (name, source) in [(StyleProjectSources.resolverFile, resolver), (StyleProjectSources.resourcesFile, resources),
                               (StyleProjectSources.stylesFile, styles)] {
            let data = try Data(contentsOf: source)
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            files[name] = SHA256Digest.hex(of: data)
        }
        let manifest = Manifest(format: "swift-styles.project/1", revision: 0, files: files)
        try JSONEncoder.sorted.encode(manifest).write(to: directory.appendingPathComponent(StyleProjectSources.manifestFile))
        return StyleProjectStore(directory: directory)
    }

    /// Creates a project folder from sources in memory, at revision 0.
    public static func create(at directory: URL, sources: StyleProjectSources) throws -> StyleProjectStore {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: directory.path) else { throw CocoaError(.fileWriteFileExists) }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var files: [String: String] = [:]
        for (name, value) in [(StyleProjectSources.resolverFile, sources.resolver),
                              (StyleProjectSources.resourcesFile, sources.resources),
                              (StyleProjectSources.stylesFile, sources.styles)] {
            let data = try StyleProjectSources.encoded(value)
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            files[name] = SHA256Digest.hex(of: data)
        }
        let manifest = Manifest(format: "swift-styles.project/1", revision: 0, files: files)
        try JSONEncoder.sorted.encode(manifest).write(to: directory.appendingPathComponent(StyleProjectSources.manifestFile))
        return StyleProjectStore(directory: directory)
    }

    /// Reads the project from local files and checks every digest. Nothing is fetched.
    public func open() throws -> StyleProjectDraft {
        let manifestURL = directory.appendingPathComponent(StyleProjectSources.manifestFile)
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        var data: [String: Data] = [:]
        for name in [StyleProjectSources.resolverFile, StyleProjectSources.resourcesFile, StyleProjectSources.stylesFile] {
            let bytes = try Data(contentsOf: directory.appendingPathComponent(name))
            guard manifest.files[name] == SHA256Digest.hex(of: bytes) else { throw StyleProjectError.damaged(name) }
            data[name] = bytes
        }
        let sources = try StyleProjectSources(
            resolver: data[StyleProjectSources.resolverFile]!, resources: data[StyleProjectSources.resourcesFile]!,
            styles: data[StyleProjectSources.stylesFile]!)
        return StyleProjectDraft(sources: sources, baseRevision: manifest.revision)
    }

    /// The stored revision.
    public func revision() throws -> Int {
        try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: directory.appendingPathComponent(StyleProjectSources.manifestFile))).revision
    }

    /// Validates the draft by compiling it, checks that nobody saved since it was opened, then
    /// writes sources, bindings, styles and assignments together: everything goes to a new
    /// folder that replaces the old one, which is kept until the new one is in place.
    @discardableResult
    public func save(_ draft: StyleProjectDraft) throws -> Int {
        let current = try revision()
        guard current == draft.baseRevision else {
            throw StyleProjectError.revisionConflict(expected: draft.baseRevision, found: current)
        }
        _ = try draft.sources.compile(revision: current + 1)
        let manager = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(".\(directory.lastPathComponent).saving-\(UUID().uuidString)")
        let backup = parent.appendingPathComponent(".\(directory.lastPathComponent).previous-\(UUID().uuidString)")
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        var files: [String: String] = [:]
        for (name, value) in [(StyleProjectSources.resolverFile, draft.sources.resolver),
                              (StyleProjectSources.resourcesFile, draft.sources.resources),
                              (StyleProjectSources.stylesFile, draft.sources.styles)] {
            let data = try StyleProjectSources.encoded(value)
            try data.write(to: staging.appendingPathComponent(name))
            files[name] = SHA256Digest.hex(of: data)
        }
        let manifest = Manifest(format: "swift-styles.project/1", revision: current + 1, files: files)
        try JSONEncoder.sorted.encode(manifest).write(to: staging.appendingPathComponent(StyleProjectSources.manifestFile))
        try manager.moveItem(at: directory, to: backup)
        do {
            try manager.moveItem(at: staging, to: directory)
        } catch {
            try? manager.moveItem(at: backup, to: directory)
            throw error
        }
        try? manager.removeItem(at: backup)
        return current + 1
    }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

/// SHA-256 of resource bytes, as bindings and manifests record it.
public enum ResourceDigest {
    public static func sha256(_ data: Data) -> String { SHA256Digest.hex(of: data) }
}
