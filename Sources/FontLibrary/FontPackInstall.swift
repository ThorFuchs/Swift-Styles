import Foundation

extension FontLibraryIndex {
    /// Imports the font files of one family that the app loaded, with the
    /// license the app checked. Either every file is imported or none.
    ///
    /// Files the library already has are skipped, so a font the person
    /// imported before stays theirs.
    ///
    /// - Parameters:
    ///   - origin: Where the family came from, kept as the faces' original
    ///     file name. Give it a prefix of its own to find the faces again.
    ///   - license: The license status of the faces.
    ///   - reader: Reads the faces of a font; Core Text by default.
    /// - Returns: The new faces.
    @discardableResult
    public mutating func installFamily(
        files: [URL], origin: String, license: String, reader: @escaping FontFaceReader = FontFileReader.coreText
    ) throws -> [FontFace] {
        var known = Set(faces.map(\.id))
        var added: [FontFace] = []
        do {
            for file in files {
                let new = try store.importFile(at: file, knownFaceIDs: known, reader: reader) { _ in }
                known.formUnion(new.map(\.id))
                added += new.map { face in
                    var face = face
                    face.originalFileName = origin
                    face.licenseStatus = license
                    return face
                }
            }
            if !added.isEmpty { try save(faces + added) }
        } catch {
            let used = Set(faces.map(\.assetFileName))
            for name in Set(added.map(\.assetFileName)) where !used.contains(name) {
                try? store.removeAsset(fileName: name)
            }
            throw error
        }
        faces = Self.sorted(faces + added)
        recordAdded(added)
        return added
    }
}
