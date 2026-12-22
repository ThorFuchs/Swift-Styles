import Foundation
import Testing

@testable import FontLibrary

private func family(_ name: String, category: String = "serif", variants: [String] = ["regular"]) -> GoogleFontFamily {
    GoogleFontFamily(
        family: name, category: category, variants: variants, subsets: ["latin"], version: "v1",
        lastModified: nil,
        files: Dictionary(
            uniqueKeysWithValues: variants.map {
                ($0, "https://fonts.gstatic.com/s/\(name.lowercased())/v1/\($0).ttf")
            }),
        menu: nil)
}

private let ofl = Data(
    ("Copyright 2024 The Project Authors\nSIL OPEN FONT LICENSE Version 1.1\n"
        + String(repeating: "OFL terms. ", count: 30)).utf8)

private func literataDownload() -> GoogleFontDownloadedFace {
    GoogleFontDownloadedFace(
        family: "Literata", variant: "regular", version: "v12",
        fontURL: URL(string: "https://fonts.gstatic.com/s/literata/v12/face.ttf")!,
        fontData: fakeTrueType("literata"), fileExtension: "ttf",
        license: GoogleFontLicense(
            label: "SIL Open Font License 1.1",
            sourceURL: URL(string: "https://raw.githubusercontent.com/google/fonts/main/ofl/literata/OFL.txt")!,
            bytes: ofl))
}

@Suite("Font library index")
struct FontLibraryIndexTests {
    @Test func importsKeepsAndRemovesFaces() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let folder = temporary.store.root.appendingPathComponent("Import")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Literata-Regular.ttf")
        try fakeTrueType("literata").write(to: source)
        let notAFont = folder.appendingPathComponent("readme.ttf")
        try Data("hello".utf8).write(to: notAFont)

        var index = FontLibraryIndex(store: temporary.store)
        #expect(index.faces.isEmpty)
        let fontReader: FontFaceReader = { data in data == fakeTrueType("literata") ? [literataRegular] : nil }
        let result = index.importFiles([source, notAFont, source], reader: fontReader)
        #expect(result.added.map(\.postScriptName) == ["Literata-Regular"])
        #expect(result.failed.map(\.0) == [notAFont])
        #expect(index.families == ["Literata"])
        #expect(index.fontData() == [fakeTrueType("literata")])

        // The index survives a restart.
        #expect(FontLibraryIndex(store: temporary.store).faces == index.faces)

        try index.remove(index.faces)
        #expect(index.faces.isEmpty)
        #expect(FontLibraryIndex(store: temporary.store).faces.isEmpty)
        #expect(temporary.files(in: "Assets").isEmpty)
    }

    @Test func installsGoogleFontsWithTheirLicense() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = FontLibraryIndex(store: temporary.store)
        let literata = family("Literata", variants: ["regular", "700"])
        #expect(index.installedVariants(of: literata).isEmpty)

        let faces = try index.install(literataDownload(), reader: reader([literataRegular]))
        #expect(faces.map(\.licenseStatus) == ["SIL Open Font License 1.1"])
        #expect(index.families == ["Literata"])
        #expect(index.installedVariants(of: literata) == ["regular"])
        #expect(index.googleFontsVariants() == ["Literata": ["regular"]])
        let face = try #require(index.faces.first)
        #expect(index.licenseText(for: face)?.contains("SIL OPEN FONT LICENSE") == true)

        // Installing again keeps one face, and the index survives a restart.
        try index.install(literataDownload(), reader: reader([literataRegular]))
        #expect(index.faces.count == 1)
        #expect(FontLibraryIndex(store: temporary.store).faces == index.faces)
    }

    @Test func refusesAFontOfAnotherFamily() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        var index = FontLibraryIndex(store: temporary.store)
        let other = FontFaceName(postScriptName: "Other-Regular", familyName: "Other", styleName: "Regular")
        #expect(throws: GoogleFontsInstallError.familyMismatch) {
            try index.install(literataDownload(), reader: reader([other]))
        }
        #expect(index.faces.isEmpty)
    }
}

@Suite("Google Fonts browser")
struct GoogleFontsBrowserTests {
    @Test func searchPrefersNamesThatStartWithTheQuery() {
        let families = [
            family("Noto Serif"), family("Literata"), family("Merriweather"),
            family("Roboto", category: "sans-serif"), family("Roboto Serif"),
        ]
        #expect(GoogleFontsBrowser.search(families, query: "").count == 5)
        #expect(GoogleFontsBrowser.search(families, query: "serif").map(\.family) == ["Noto Serif", "Roboto Serif"])
        #expect(GoogleFontsBrowser.search(families, query: "rob").map(\.family) == ["Roboto", "Roboto Serif"])
        #expect(GoogleFontsBrowser.search(families, query: "", category: "sans-serif").map(\.family) == ["Roboto"])
        #expect(GoogleFontsBrowser.search(families, query: "  lit ").map(\.family) == ["Literata"])
    }

    @Test func variantsReadLikeStyles() {
        #expect(GoogleFontsBrowser.title(of: "regular") == "Regular")
        #expect(GoogleFontsBrowser.title(of: "italic") == "Italic")
        #expect(GoogleFontsBrowser.title(of: "700") == "Bold")
        #expect(GoogleFontsBrowser.title(of: "300italic") == "Light Italic")
        #expect(
            GoogleFontsBrowser.sortedVariants(["700", "italic", "regular", "100", "700italic"])
                == ["100", "regular", "italic", "700", "700italic"])
    }

    @Test func cachedCatalogsExpireAfterAWeek() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(GoogleFontsBrowser.isFresh(fetchedAt: now.addingTimeInterval(-3600), now: now))
        #expect(!GoogleFontsBrowser.isFresh(fetchedAt: now.addingTimeInterval(-8 * 24 * 3600), now: now))
        #expect(!GoogleFontsBrowser.isFresh(fetchedAt: now.addingTimeInterval(3600), now: now))
    }
}
