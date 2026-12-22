// Adapted from Swift-DocStudio with generic examples and terminology.
#if canImport(SwiftUI)
import FontLibrary
import Foundation
import Observation

/// An app's font library for its views: the faces, import, removal and
/// Google Fonts, shared by all windows.
///
/// `revision` counts changes, so an app can rebuild what it made from the
/// fonts, such as a Typst font set, when it changes.
@MainActor
@Observable
public final class FontLibraryModel {
    /// The faces in the library.
    public private(set) var faces: [FontFace] = []
    /// Counts up with each change to the faces.
    public private(set) var revision = 0
    /// Why the last import or removal failed.
    public private(set) var failure: String?

    /// The Google Fonts catalog, once loaded.
    public private(set) var catalog: [GoogleFontFamily] = []
    /// When the catalog was fetched from Google.
    public private(set) var catalogDate: Date?
    /// Whether the catalog is being fetched.
    public private(set) var loadingCatalog = false
    /// The Google Fonts families being downloaded.
    public private(set) var downloading: Set<String> = []
    /// Why the catalog or a download failed.
    public private(set) var googleFontsFailure: String?
    /// The installed Google Fonts variants, by family.
    public private(set) var googleFontsVariants: [String: Set<String>] = [:]
    /// Whether a Google Fonts API key is stored.
    public private(set) var hasGoogleFontsKey = false

    @ObservationIgnored private var index: FontLibraryIndex?
    @ObservationIgnored private let keychain: GoogleFontsKeychain
    @ObservationIgnored private let catalogCache: GoogleFontsCatalogCache?
    @ObservationIgnored private let reader: FontFaceReader

    /// A library.
    /// - Parameters:
    ///   - index: The library's index; `nil` if its folder is unavailable.
    ///   - keychainService: The Keychain service of the Google Fonts API key,
    ///     such as `org.example.reader.google-fonts`.
    ///   - catalogCache: Where the Google Fonts catalog is cached.
    ///   - reader: Reads the faces of a font; Core Text by default.
    public init(
        index: FontLibraryIndex?, keychainService: String, catalogCache: GoogleFontsCatalogCache?,
        reader: @escaping FontFaceReader = FontFileReader.coreText
    ) {
        self.index = index
        self.keychain = GoogleFontsKeychain(service: keychainService)
        self.catalogCache = catalogCache
        self.reader = reader
        if index == nil { failure = "The font library’s folder is unavailable." }
        hasGoogleFontsKey = keychain.read() != nil
        refresh()
    }

    /// The library of an app in Application Support: fonts in `<app>/Fonts`,
    /// the catalog in the app's Caches folder.
    public convenience init(application: String, keychainService: String) {
        self.init(
            index: try? FontLibraryIndex.forApplication("\(application)/Fonts"), keychainService: keychainService,
            catalogCache: try? GoogleFontsCatalogCache.forApplication(application))
    }

    /// Where the font files are.
    public var store: FontAssetStore? { index?.store }

    /// The families, sorted.
    public var families: [String] { index?.families ?? [] }

    /// The faces of a family.
    public func faces(of family: String) -> [FontFace] { faces.filter { $0.familyName == family } }

    /// The library's font files.
    public var fontData: [Data] { index?.fontData() ?? [] }

    /// Imports font files the user chose.
    public func importFiles(_ urls: [URL]) {
        guard var index else { return }
        let access = urls.map { $0.startAccessingSecurityScopedResource() }
        defer { for (url, started) in zip(urls, access) where started { url.stopAccessingSecurityScopedResource() } }
        let result = index.importFiles(urls, reader: reader)
        self.index = index
        failure =
            result.failed.isEmpty
            ? nil
            : result.failed.map { url, error in "\(url.lastPathComponent): \(error.localizedDescription)" }
                .joined(separator: "\n")
        changed()
    }

    /// Removes faces from the library.
    public func remove(_ removed: [FontFace]) {
        guard var index else { return }
        do {
            try index.remove(removed)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        self.index = index
        changed()
    }

    // MARK: Google Fonts

    /// Stores the Google Fonts API key in the Keychain.
    public func saveGoogleFontsKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try keychain.save(trimmed)
            hasGoogleFontsKey = true
            googleFontsFailure = nil
        } catch {
            googleFontsFailure = error.localizedDescription
        }
    }

    /// Removes the Google Fonts API key from the Keychain.
    public func deleteGoogleFontsKey() {
        keychain.delete()
        hasGoogleFontsKey = false
    }

    /// Loads the catalog: from the cache while it is fresh, otherwise from
    /// Google with the stored key.
    /// - Parameter refresh: Fetch from Google even if the cache is fresh.
    public func loadCatalog(refresh: Bool = false) async {
        if !refresh, let cached = catalogCache?.load() {
            catalog = cached.1
            catalogDate = cached.0
            if GoogleFontsBrowser.isFresh(fetchedAt: cached.0) { return }
        }
        guard let key = keychain.read() else {
            hasGoogleFontsKey = false
            return
        }
        loadingCatalog = true
        defer { loadingCatalog = false }
        do {
            let items = try await GoogleFontsAPI.catalog(apiKey: key)
            let now = Date()
            try? catalogCache?.save(items, fetchedAt: now)
            catalog = items
            catalogDate = now
            googleFontsFailure = nil
        } catch {
            googleFontsFailure = error.localizedDescription
        }
    }

    /// The family of the catalog with a name, if the catalog is loaded.
    public func catalogFamily(named name: String) -> GoogleFontFamily? {
        catalog.first { $0.family.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The variants of a family that are in the library.
    public func installedVariants(of family: GoogleFontFamily) -> Set<String> {
        googleFontsVariants[family.family] ?? []
    }

    /// The license a face was installed with from Google Fonts.
    public func licenseText(for face: FontFace) -> String? {
        index?.licenseText(for: face)
    }

    /// Downloads variants of a family, with its license, into the library.
    public func download(_ family: GoogleFontFamily, variants: [String]) async {
        guard index != nil, !downloading.contains(family.family) else { return }
        downloading.insert(family.family)
        defer { downloading.remove(family.family) }
        var failures: [String] = []
        for variant in variants {
            do {
                let face = try await GoogleFontsAPI.download(family: family, variant: variant)
                guard var index else { return }
                try index.install(face, reader: reader)
                self.index = index
            } catch {
                failures.append(
                    "\(family.family) \(GoogleFontsBrowser.title(of: variant)): \(error.localizedDescription)")
            }
        }
        changed()
        googleFontsFailure = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    private func changed() {
        refresh()
        revision += 1
    }

    private func refresh() {
        faces = index?.faces ?? []
        googleFontsVariants = index?.googleFontsVariants() ?? [:]
        #if canImport(CoreText)
        // Registered at launch too, so the views show each face in itself.
        if let index { FontPreviewRegistry.register(faces, in: index.store) }
        #endif
    }
}
#endif
