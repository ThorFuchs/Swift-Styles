import Foundation
import Testing

@testable import FontLibrary

/// Reads the family and style from fake font bytes such as `Literata-Bold`.
private let namedReader: FontFaceReader = { data in
    guard let name = String(data: data.dropFirst(16), encoding: .utf8), name.contains("-") else { return nil }
    let parts = name.split(separator: "-").map(String.init)
    return [FontFaceName(postScriptName: name, familyName: parts[0], styleName: parts[1])]
}

@Suite("Font organization")
struct FontOrganizationTests {
    /// A library with fake faces of these PostScript names.
    private func library(_ names: [String], in temporary: TemporaryStore) throws -> FontLibraryIndex {
        var index = FontLibraryIndex(store: temporary.store)
        let result = index.importFiles(try files(names, in: temporary), reader: namedReader)
        #expect(result.failed.isEmpty && result.added.count == names.count)
        return index
    }

    private func files(_ names: [String], in temporary: TemporaryStore) throws -> [URL] {
        let folder = temporary.store.root.appendingPathComponent("Import")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try names.map { name in
            let url = folder.appendingPathComponent("\(name).ttf")
            try fakeTrueType(name).write(to: url)
            return url
        }
    }

    @Test func favoritesCollectionsAndDatesSurviveARestart() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let before = Date()
        var index = try library(["Literata-Regular", "Literata-Bold", "Inter-Regular"], in: temporary)
        let literata = index.faces.filter { $0.familyName == "Literata" }
        try index.setFavorite(true, for: literata)
        let books = try index.createCollection(named: "  Books ")
        try index.add(literata, toCollection: books.id)
        try index.add(literata, toCollection: books.id)
        try index.renameCollection(books.id, to: "Novels")

        let reopened = FontLibraryIndex(store: temporary.store)
        #expect(reopened.organization == index.organization)
        #expect(reopened.organization.collections.map(\.name) == ["Novels"])
        #expect(reopened.faces(in: reopened.organization.collections[0]) == literata)
        #expect(reopened.faces.filter(reopened.isFavorite) == literata)
        #expect(reopened.organization.addedAt.count == 3)
        #expect(reopened.organization.addedAt.values.allSatisfy { $0 >= before && $0 <= Date() })

        try index.setFavorite(false, for: [literata[0]])
        try index.remove([literata[0]], fromCollection: books.id)
        #expect(index.organization.favorites == [literata[1].id])
        #expect(index.faces(in: index.organization.collections[0]) == [literata[1]])
        try index.deleteCollection(books.id)
        #expect(index.organization.collections.isEmpty && index.faces.count == 3)
    }

    @Test func refusesEmptyNamesAndUnknownCollections() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = FontLibraryIndex(store: temporary.store)
        #expect(throws: FontOrganizationError.emptyName) { try index.createCollection(named: " \n") }
        #expect(throws: FontOrganizationError.unknownCollection) { try index.add([], toCollection: UUID()) }
    }

    @Test func aRemovedFaceLeavesFavoritesAndCollections() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = try library(["Literata-Regular"], in: temporary)
        let collection = try index.createCollection(named: "Books")
        try index.add(index.faces, toCollection: collection.id)
        try index.setFavorite(true, for: index.faces)
        try index.remove(index.faces)
        let reopened = FontLibraryIndex(store: temporary.store)
        #expect(reopened.organization.favorites.isEmpty && reopened.organization.addedAt.isEmpty)
        #expect(reopened.organization.collections.map(\.faceIDs) == [[]])
    }

    @Test func aLibraryFromBeforeOrganizationOpens() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let faces = try library(["Literata-Regular"], in: temporary).faces
        try FileManager.default.removeItem(at: temporary.store.root.appendingPathComponent("organization.json"))
        let index = FontLibraryIndex(store: temporary.store)
        #expect(index.faces == faces)
        #expect(index.organization == FontOrganization())
    }

    @Test func anUnreadableFileIsSetAside() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        _ = try library(["Literata-Regular"], in: temporary)
        var index = FontLibraryIndex(store: temporary.store)
        let newer = Data(#"{"formatVersion": 99}"#.utf8)
        try newer.write(to: index.organizationURL)
        index = FontLibraryIndex(store: temporary.store)
        #expect(index.organization == FontOrganization())
        try index.setFavorite(true, for: index.faces)
        #expect(try Data(contentsOf: index.organizationURL.appendingPathExtension("unreadable")) == newer)
        #expect(FontLibraryIndex(store: temporary.store).organization.favorites.count == 1)
    }

    @Test func adoptsRecordsOfAnotherDatabaseOnce() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        // The files are in the store, the records are kept elsewhere.
        let records = try library(["Literata-Regular", "Inter-Regular", "Lost-Regular"], in: temporary).faces
        for name in ["faces.json", "organization.json"] {
            try FileManager.default.removeItem(at: temporary.store.root.appendingPathComponent(name))
        }
        let lost = try #require(records.first { $0.familyName == "Lost" })
        try temporary.store.removeAsset(fileName: lost.assetFileName)
        let inter = try #require(records.first { $0.familyName == "Inter" })
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let old = FontOrganization(
            favorites: [inter.id, lost.id],
            collections: [FontCollection(name: "Books", createdAt: date, faceIDs: records.map(\.id))],
            addedAt: Dictionary(uniqueKeysWithValues: records.map { ($0.id, date) }))

        var index = FontLibraryIndex(store: temporary.store)
        #expect(try index.adopt(records, organization: old) == [lost])
        #expect(index.faces == records.filter { $0 != lost })
        #expect(index.organization.favorites == [inter.id])
        #expect(index.organization.collections.map(\.id) == old.collections.map(\.id))
        #expect(Set(index.organization.collections[0].faceIDs) == Set(index.faces.map(\.id)))
        #expect(index.organization.addedAt == Dictionary(uniqueKeysWithValues: index.faces.map { ($0.id, date) }))

        let once = index
        try index.adopt(records, organization: old)
        #expect(index.faces == once.faces && index.organization == once.organization)
        let reopened = FontLibraryIndex(store: temporary.store)
        #expect(reopened.faces == once.faces && reopened.organization == once.organization)
    }

    @Test func adoptingNothingStillWritesTheIndex() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = FontLibraryIndex(store: temporary.store)
        try index.adopt([], organization: FontOrganization())
        #expect(FileManager.default.fileExists(atPath: index.url.path))
    }

    @Test func installsALoadedFamilyWholeOrNotAtAll() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = try library(["Literata-Regular"], in: temporary)
        let own = index.faces
        let family = try files(["Literata-Regular", "Literata-Bold"], in: temporary)
        let broken = temporary.store.root.appendingPathComponent("Import/broken.ttf")
        try Data("not a font".utf8).write(to: broken)

        #expect(throws: FontImportError.invalidFont) {
            try index.installFamily(files: family + [broken], origin: "Pack", license: "OFL", reader: namedReader)
        }
        #expect(index.faces == own && temporary.files(in: "Assets").count == 1)

        let added = try index.installFamily(files: family, origin: "Pack", license: "OFL", reader: namedReader)
        #expect(added.map(\.postScriptName) == ["Literata-Bold"])
        #expect(added.map(\.originalFileName) == ["Pack"] && added.map(\.licenseStatus) == ["OFL"])
        #expect(index.faces.first { $0.id == own[0].id } == own[0])
        #expect(FontLibraryIndex(store: temporary.store).faces == index.faces)
        #expect(index.organization.addedAt[added[0].id] != nil)
    }

    @Test func menuFontsComeOnlyFromGoogleAndStayApart() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        func family(menu: String?) -> GoogleFontFamily {
            GoogleFontFamily(
                family: "Literata", category: "serif", variants: ["regular"], subsets: ["latin"], version: "v1",
                lastModified: nil, files: [:], menu: menu)
        }
        let google = family(menu: "http://fonts.gstatic.com/s/literata/v1/menu.ttf")
        let name = try #require(GoogleFontsMenuFonts.fileName(for: google))
        #expect(name.hasSuffix(".ttf") && name.count == 68)
        #expect(GoogleFontsMenuFonts.fileName(for: family(menu: "https://example.com/s/menu.ttf")) == nil)
        #expect(GoogleFontsMenuFonts.fileName(for: family(menu: nil)) == nil)

        let menuFonts = GoogleFontsMenuFonts(store: temporary.store)
        #expect(menuFonts.stored(for: google) == nil)
        let file = temporary.store.root.appendingPathComponent("MenuFonts/\(name)")
        try Data("not a font at all".utf8).write(to: file)
        #expect(menuFonts.stored(for: google) == nil)
        try fakeTrueType("menu").write(to: file)
        #expect(menuFonts.stored(for: google) == fakeTrueType("menu"))
        #expect(FontLibraryIndex(store: temporary.store).faces.isEmpty)
    }
}
