// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// The app's font library: the faces it holds, kept in `faces.json` next to
/// the font files of a ``FontAssetStore``.
public struct FontLibraryIndex: Sendable {
    /// Where the font files and the index are.
    public let store: FontAssetStore
    /// The faces, sorted by family and style.
    public internal(set) var faces: [FontFace] = []

    /// The index file.
    public var url: URL { store.root.appendingPathComponent("faces.json") }

    /// Reads the index of `store`; a missing or unreadable index is empty.
    public init(store: FontAssetStore) {
        self.store = store
        if let data = try? Data(contentsOf: url), let faces = try? JSONDecoder().decode([FontFace].self, from: data) {
            self.faces = Self.sorted(faces)
        }
    }

    /// The library of an app in its Application Support folder, such as
    /// `Reader/Fonts`.
    public static func forApplication(_ path: String) throws -> FontLibraryIndex {
        FontLibraryIndex(store: try FontAssetStore.forApplication(path))
    }

    /// The families, sorted.
    public var families: [String] {
        Array(Set(faces.map(\.familyName))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The bytes of every font file whose face is in the index, such as for
    /// Typst.
    public func fontData() -> [Data] {
        store.fontData(for: faces)
    }

    /// Imports font files. Files that aren't fonts are reported, the others
    /// still imported.
    /// - Parameter reader: Reads the faces of a font; Core Text by default.
    /// - Returns: The new faces, and the files that failed with why.
    @discardableResult
    public mutating func importFiles(
        _ urls: [URL], reader: @escaping FontFaceReader = FontFileReader.coreText
    ) -> (added: [FontFace], failed: [(URL, Error)]) {
        var added: [FontFace] = []
        var failed: [(URL, Error)] = []
        for url in urls {
            do {
                var known = Set(faces.map(\.id))
                known.formUnion(added.map(\.id))
                let new = try store.importFile(at: url, knownFaceIDs: known, reader: reader) { newFaces in
                    try save(faces + added + newFaces)
                }
                added += new
            } catch {
                failed.append((url, error))
            }
        }
        faces = Self.sorted(faces + added)
        return (added, failed)
    }

    /// Removes faces, and their font files once no face uses them.
    public mutating func remove(_ removed: [FontFace]) throws {
        let ids = Set(removed.map(\.id))
        let kept = faces.filter { !ids.contains($0.id) }
        try save(kept)
        faces = kept
        let used = Set(kept.map(\.assetFileName))
        for name in Set(removed.map(\.assetFileName)) where !used.contains(name) {
            try? store.removeAsset(fileName: name)
        }
    }

    /// Writes the index.
    public func save(_ faces: [FontFace]) throws {
        try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Self.sorted(faces)).write(to: url, options: .atomic)
    }

    /// Faces sorted by family and style.
    public static func sorted(_ faces: [FontFace]) -> [FontFace] {
        faces.sorted { lhs, rhs in
            if lhs.familyName != rhs.familyName {
                return lhs.familyName.localizedStandardCompare(rhs.familyName) == .orderedAscending
            }
            return lhs.styleName.localizedStandardCompare(rhs.styleName) == .orderedAscending
        }
    }
}
