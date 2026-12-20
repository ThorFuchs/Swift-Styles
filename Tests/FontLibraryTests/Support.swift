import Foundation

@testable import FontLibrary

/// A temporary font store, deleted with `cleanUp()`.
struct TemporaryStore {
    let store: FontAssetStore

    init() {
        store = FontAssetStore(
            root: FileManager.default.temporaryDirectory.appendingPathComponent("FontLibraryTests-\(UUID().uuidString)")
        )
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: store.root)
    }

    func files(in folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: store.root.appendingPathComponent(folder).path)) ?? []
    }
}

/// Bytes with a TrueType header; a fake reader stands in for Core Text.
func fakeTrueType(_ tag: String) -> Data {
    Data([0, 1, 0, 0]) + Data(repeating: 0, count: 12) + Data(tag.utf8)
}

/// A reader that finds the given faces in any data.
func reader(_ names: [FontFaceName]?) -> FontFaceReader {
    { _ in names }
}

let literataRegular = FontFaceName(postScriptName: "Literata-Regular", familyName: "Literata", styleName: "Regular")
let literataItalic = FontFaceName(postScriptName: "Literata-Italic", familyName: "Literata", styleName: "Italic")

struct PersistFailure: Error {}
