import Foundation
import Testing

@testable import FontLibrary

/// Offline: no API key and no network.
struct GoogleFontsTests {
    @Test func catalogDecodesTheDocumentedResponseShape() throws {
        let sample = """
            {
              "kind": "webfonts#webfontList",
              "items": [
                {
                  "family": "Literata",
                  "category": "serif",
                  "variants": ["regular", "700", "italic"],
                  "subsets": ["latin", "latin-ext"],
                  "version": "v12",
                  "lastModified": "2026-01-01",
                  "menu": "http://fonts.gstatic.com/s/literata/v12/menu.ttf",
                  "files": {
                    "regular": "http://fonts.gstatic.com/s/literata/v12/face.ttf",
                    "700": "https://fonts.gstatic.com/s/literata/v12/bold.ttf"
                  }
                }
              ]
            }
            """
        let fonts = try GoogleFontsAPI.decodeCatalog(Data(sample.utf8))
        let family = try #require(fonts.first)
        #expect(fonts.count == 1)
        #expect(family.family == "Literata")
        #expect(family.preferredVariant == "regular")
        #expect(family.subsets == ["latin", "latin-ext"])
        #expect(family.version == "v12")
        #expect(GoogleFontsPolicy.fontURL(family.menu ?? "")?.scheme == "https")
        let file = try #require(GoogleFontsPolicy.fontURL(family.files["regular"]!))
        #expect(file.scheme == "https")
        #expect(file.host == "fonts.gstatic.com")
    }

    @Test func fontURLsMustBeGoogleHTTPSFonts() {
        let valid = "https://fonts.gstatic.com/s/inter/v1/font.ttf"
        #expect(GoogleFontsPolicy.fontURL(valid)?.absoluteString == valid)
        #expect(GoogleFontsPolicy.fontURL("http://fonts.gstatic.com/s/inter/v1/font.otf")?.scheme == "https")
        for invalid in [
            "https://evil.example/s/inter/v1/font.ttf",
            "https://fonts.gstatic.com.evil.example/s/inter/v1/font.ttf",
            "file:///tmp/font.ttf",
            "https://fonts.gstatic.com/public/font.ttf",
            "https://fonts.gstatic.com/s/inter/font.woff2",
            "https://user:password@fonts.gstatic.com/s/inter/font.ttf",
            "https://fonts.gstatic.com/s/inter/font.ttf?tracking=1",
            "https://fonts.gstatic.com/s/../private/font.ttf",
        ] {
            #expect(GoogleFontsPolicy.fontURL(invalid) == nil)
        }
    }

    @Test func licenseSourceAndContentMustBothBeApproved() {
        let paths = GoogleFontsPolicy.licenseCandidates(family: "Source Serif 4")
        #expect(paths.count == 3)
        #expect(
            paths[0].0.absoluteString == "https://raw.githubusercontent.com/google/fonts/main/ofl/sourceserif4/OFL.txt")
        #expect(GoogleFontsPolicy.familySlug("../../") == nil)
        #expect(GoogleFontsPolicy.familySlug("Literata") == "literata")
        #expect(GoogleFontsPolicy.verifiesLicense(oflText, label: "SIL Open Font License 1.1"))
        #expect(
            !GoogleFontsPolicy.verifiesLicense(
                Data("Copyright only, no actual license.".utf8), label: "SIL Open Font License 1.1"))
        #expect(!GoogleFontsPolicy.verifiesLicense(oflText, label: "Apache 2.0"))
    }

    @Test func catalogsThatAreEmptyOrTooLargeAreRejected() {
        #expect(throws: GoogleFontsFailure.unexpectedResponse) { try GoogleFontsAPI.decodeCatalog(Data("{}".utf8)) }
        #expect(throws: GoogleFontsFailure.unexpectedResponse) {
            try GoogleFontsAPI.decodeCatalog(Data(#"{"items":[]}"#.utf8))
        }
        #expect(throws: GoogleFontsFailure.catalogUnavailable) {
            try GoogleFontsAPI.decodeCatalog(Data(repeating: 0, count: GoogleFontsPolicy.maximumCatalogBytes + 1))
        }
    }

    @Test func catalogCacheRoundTrips() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = GoogleFontsCatalogCache(url: folder.appendingPathComponent("catalog.json"))
        #expect(cache.load() == nil)
        let fetched = Date(timeIntervalSince1970: 1_000)
        try cache.save([literata], fetchedAt: fetched)
        let loaded = try #require(cache.load())
        #expect(loaded.0 == fetched)
        #expect(loaded.1 == [literata])
    }

    @Test func receiptsAreVersionedAndHoldNoCredentials() throws {
        let receipt = GoogleFontInstallReceipt(
            formatVersion: 1, provider: "google-fonts", family: "Literata", variant: "regular",
            catalogVersion: "v12", fontURL: "https://fonts.gstatic.com/s/literata/v12/font.ttf",
            fontSHA256: String(repeating: "a", count: 64), license: "SIL Open Font License 1.1",
            licenseURL: "https://raw.githubusercontent.com/google/fonts/main/ofl/literata/OFL.txt",
            licenseSHA256: String(repeating: "b", count: 64), installedAt: Date(timeIntervalSince1970: 100))
        let bytes = try JSONEncoder().encode(receipt)
        #expect(try JSONDecoder().decode(GoogleFontInstallReceipt.self, from: bytes) == receipt)
        let json = String(data: bytes, encoding: .utf8) ?? ""
        #expect(!json.contains("key="))
        #expect(!json.contains("apiKey"))
    }

    @Test func installWritesLicenseReceiptAndLicensedFaces() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let installer = GoogleFontsInstaller(store: temporary.store)
        var saved: [FontFace] = []
        let faces = try installer.install(download(), reader: reader([literataRegular])) { saved = $0 }

        #expect(faces == saved)
        let face = try #require(faces.first)
        #expect(face.licenseStatus == "SIL Open Font License 1.1")
        #expect(face.originalFileName == "Google Fonts · Literata · regular · v12")
        #expect(installer.receipt(for: face)?.variant == "regular")
        #expect(installer.isInstalled(family: "Literata", variant: "regular", faces: faces))
        #expect(!installer.isInstalled(family: "Literata", variant: "700", faces: faces))
        #expect(installer.installedFace(for: "Literata", faces: faces) == face)
        #expect(installer.licenseText(for: face)?.contains("SIL OPEN FONT LICENSE") == true)

        var unverified = face
        unverified.licenseStatus = FontFace.notVerified
        #expect(installer.receipt(for: unverified) == nil)

        // Installing again is accepted and changes nothing on disk.
        try installer.install(download(), reader: reader([literataRegular])) { _ in }
        #expect(temporary.files(in: "Manifests").count == 1)
        #expect(temporary.files(in: "Licenses").count == 1)
    }

    @Test func installRefusesAnotherFamilyBeforeWriting() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        let other = FontFaceName(postScriptName: "Other-Regular", familyName: "Other", styleName: "Regular")
        #expect(throws: GoogleFontsInstallError.familyMismatch) {
            try GoogleFontsInstaller(store: temporary.store).install(download(), reader: reader([other])) { _ in }
        }
        #expect(throws: GoogleFontsInstallError.invalidFont) {
            try GoogleFontsInstaller(store: temporary.store).install(download(), reader: reader(nil)) { _ in }
        }
        #expect(temporary.files(in: "Assets").isEmpty)
        #expect(temporary.files(in: "Manifests").isEmpty)
        #expect(temporary.files(in: "Licenses").isEmpty)
    }

    @Test func aFailedInstallLeavesNothingBehind() throws {
        let temporary = TemporaryStore()
        defer { temporary.cleanUp() }
        #expect(throws: PersistFailure.self) {
            try GoogleFontsInstaller(store: temporary.store).install(download(), reader: reader([literataRegular])) {
                _ in throw PersistFailure()
            }
        }
        #expect(temporary.files(in: "Assets").isEmpty)
        #expect(temporary.files(in: "Manifests").isEmpty)
        #expect(temporary.files(in: "Licenses").isEmpty)
    }

    private let oflText = Data(
        ("Copyright 2024 The Project Authors\nSIL OPEN FONT LICENSE Version 1.1\n"
            + String(repeating: "OFL terms. ", count: 30)).utf8)

    private let literata = GoogleFontFamily(
        family: "Literata", category: "serif", variants: ["regular"], subsets: ["latin"], version: "v12",
        lastModified: nil, files: ["regular": "https://fonts.gstatic.com/s/literata/v12/face.ttf"], menu: nil)

    private func download() -> GoogleFontDownloadedFace {
        GoogleFontDownloadedFace(
            family: "Literata", variant: "regular", version: "v12",
            fontURL: URL(string: "https://fonts.gstatic.com/s/literata/v12/face.ttf")!,
            fontData: fakeTrueType("literata"), fileExtension: "ttf",
            license: GoogleFontLicense(
                label: "SIL Open Font License 1.1",
                sourceURL: URL(string: "https://raw.githubusercontent.com/google/fonts/main/ofl/literata/OFL.txt")!,
                bytes: oflText))
    }
}
