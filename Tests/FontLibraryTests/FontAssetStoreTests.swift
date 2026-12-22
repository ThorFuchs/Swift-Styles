import Foundation
import Testing

@testable import FontLibrary

struct FontAssetStoreTests {
    @Test func fontHeadersAndSafeAssetNames() {
        let otf = Data("OTTO".utf8) + Data(repeating: 0, count: 12)
        let ttf = Data([0, 1, 0, 0]) + Data(repeating: 0, count: 12)
        let bogus = Data("not a font!".utf8)

        #expect(FontAssetStore.hasSupportedHeader(otf, extension: "otf"))
        #expect(!FontAssetStore.hasSupportedHeader(otf, extension: "ttf"))
        #expect(FontAssetStore.hasSupportedHeader(ttf, extension: "ttf"))
        #expect(!FontAssetStore.hasSupportedHeader(ttf, extension: "otf"))
        #expect(!FontAssetStore.hasSupportedHeader(bogus, extension: "ttf"))
        #expect(!FontAssetStore.hasSupportedHeader(ttf, extension: "woff2"))

        let digest = FontAssetStore.sha256(Data("abc".utf8))
        #expect(digest == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(FontAssetStore.storedFileName(digest: digest, extension: "otf") == "\(digest).otf")
        #expect(FontAssetStore.storedFileName(digest: "../\(digest)", extension: "otf") == nil)
        #expect(FontAssetStore.storedFileName(digest: digest, extension: "exe") == nil)
    }

    @Test func portableSHA256MatchesKnownVectors() {
        func hex(_ text: String) -> String {
            SHA256Digest.portable(Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        #expect(hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(
            hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
                == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        let long = Data(repeating: 0x61, count: 1_000)
        #expect(
            SHA256Digest.portable(long).map { String(format: "%02x", $0) }.joined()
                == SHA256Digest.hex(of: long))
    }

    @Test func assetURLRejectsNamesTheStoreWouldNotWrite() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let digest = String(repeating: "a", count: 64)
        #expect(try temporary.store.assetURL(fileName: "\(digest).ttf").lastPathComponent == "\(digest).ttf")
        for name in ["../\(digest).ttf", "\(digest).exe", "font.ttf", "\(digest).ttf.ttf"] {
            #expect(throws: FontImportError.corruptedAsset) { try temporary.store.assetURL(fileName: name) }
        }
    }

    @Test func importStoresTheFileOnceAndSkipsKnownFaces() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let data = fakeTrueType("literata")
        var saved: [FontFace] = []

        let first = try temporary.store.importFont(
            data, extension: "TTF", originalFileName: "Literata.ttf", knownFaceIDs: [],
            reader: reader([literataRegular, literataItalic])
        ) { saved += $0 }
        #expect(first.map(\.postScriptName) == ["Literata-Regular", "Literata-Italic"])
        #expect(first.allSatisfy { $0.licenseStatus == FontFace.notVerified && $0.byteCount == data.count })
        #expect(first[0].id == "\(FontAssetStore.sha256(data)):Literata-Regular")
        #expect(temporary.files(in: "Assets") == ["\(FontAssetStore.sha256(data)).ttf"])

        let again = try temporary.store.importFont(
            data, extension: "ttf", originalFileName: "Copy.ttf", knownFaceIDs: Set(saved.map(\.id)),
            reader: reader([literataRegular, literataItalic])
        ) { saved += $0 }
        #expect(again.isEmpty)
        #expect(saved.count == 2)
        #expect(temporary.store.fontData(for: saved) == [data])
    }

    @Test func invalidFontsAreRejectedWithoutWriting() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        #expect(throws: FontImportError.invalidFont) {
            try temporary.store.importFont(
                Data("fake font bytes".utf8), extension: "ttf", originalFileName: "x.ttf", knownFaceIDs: [],
                reader: reader([literataRegular])
            ) { _ in Issue.record("persisted an invalid font") }
        }
        #expect(throws: FontImportError.invalidFont) {
            try temporary.store.importFont(
                fakeTrueType("x"), extension: "ttf", originalFileName: "x.ttf", knownFaceIDs: [], reader: reader(nil)
            ) { _ in Issue.record("persisted an unreadable font") }
        }
        #expect(throws: FontImportError.unsupportedFormat) {
            try temporary.store.importFont(
                fakeTrueType("x"), extension: "woff2", originalFileName: "x.woff2", knownFaceIDs: [],
                reader: reader([literataRegular])
            ) { _ in }
        }
        #expect(throws: FontImportError.oversizedFile) {
            try temporary.store.importFont(
                fakeTrueType("x") + Data(count: FontAssetStore.maximumImportBytes), extension: "ttf",
                originalFileName: "x.ttf", knownFaceIDs: [], reader: reader([literataRegular])
            ) { _ in }
        }
        #expect(temporary.files(in: "Assets").isEmpty)
    }

    @Test func aFailedSaveRemovesTheNewFileButKeepsAnOldOne() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let data = fakeTrueType("literata")
        #expect(throws: PersistFailure.self) {
            try temporary.store.importFont(
                data, extension: "ttf", originalFileName: "x.ttf", knownFaceIDs: [], reader: reader([literataRegular])
            ) { _ in throw PersistFailure() }
        }
        #expect(temporary.files(in: "Assets").isEmpty)

        try temporary.store.importFont(
            data, extension: "ttf", originalFileName: "x.ttf", knownFaceIDs: [], reader: reader([literataRegular])
        ) { _ in }
        #expect(throws: PersistFailure.self) {
            try temporary.store.importFont(
                data, extension: "ttf", originalFileName: "x.ttf", knownFaceIDs: [], reader: reader([literataItalic])
            ) { _ in throw PersistFailure() }
        }
        #expect(temporary.files(in: "Assets").count == 1)
    }

    @Test func importFileReadsTheChosenFile() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ttf")
        try fakeTrueType("file").write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let faces = try temporary.store.importFile(at: source, knownFaceIDs: [], reader: reader([literataRegular])) {
            _ in
        }
        #expect(faces.first?.originalFileName == source.lastPathComponent)
        #expect(try Data(contentsOf: source) == fakeTrueType("file"))
    }

    @Test func fontDataLeavesOutMissingAndChangedFiles() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let a = try temporary.store.importFont(
            fakeTrueType("a"), extension: "ttf", originalFileName: "a.ttf", knownFaceIDs: [],
            reader: reader([literataRegular, literataItalic])
        ) { _ in }
        let b = try temporary.store.importFont(
            fakeTrueType("b"), extension: "ttf", originalFileName: "b.ttf", knownFaceIDs: [],
            reader: reader([literataRegular])
        ) { _ in }
        #expect(temporary.store.fontData(for: a + b) == [fakeTrueType("a"), fakeTrueType("b")])

        try Data("tampered".utf8).write(to: temporary.store.assetURL(fileName: b[0].assetFileName))
        #expect(temporary.store.fontData(for: a + b) == [fakeTrueType("a")])
        try temporary.store.removeAsset(fileName: a[0].assetFileName)
        #expect(temporary.store.fontData(for: a + b).isEmpty)
        #expect(!temporary.store.containsAsset(of: a[0]))
    }

    @Test func writingAChangedAssetIsRefused() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let data = fakeTrueType("a")
        #expect(try temporary.store.writeAsset(data, extension: "ttf") == false)
        #expect(try temporary.store.writeAsset(data, extension: "ttf") == true)
        let name = FontAssetStore.storedFileName(digest: FontAssetStore.sha256(data), extension: "ttf")!
        try Data("changed".utf8).write(to: temporary.store.assetURL(fileName: name))
        #expect(throws: FontImportError.corruptedAsset) { try temporary.store.writeAsset(data, extension: "ttf") }
    }

    #if canImport(CoreText)
    @Test func coreTextRejectsBytesThatOnlyLookLikeAFont() {
        #expect(FontFileReader.coreText(fakeTrueType("x")) == nil)
    }
    #endif
}
