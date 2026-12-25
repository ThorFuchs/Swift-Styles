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
    /// Favorites, collections and when faces were added.
    public private(set) var organization = FontOrganization()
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
    /// - Returns: The new faces. ``failure`` says which files failed.
    @discardableResult
    public func importFiles(_ urls: [URL]) -> [FontFace] {
        guard var index else { return [] }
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
        return result.added
    }

    /// Removes faces from the library.
    public func remove(_ removed: [FontFace]) {
        do {
            try removeFaces(removed)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    func removeFaces(_ removed: [FontFace]) throws {
        guard var index else { return }
        #if canImport(CoreText)
        let ids = Set(removed.map(\.id))
        let used = Set(faces.filter { !ids.contains($0.id) }.map(\.assetFileName))
        FontPreviewRegistry.unregister(removed.filter { !used.contains($0.assetFileName) }, in: index.store)
        #endif
        // Registers the faces again if they couldn't be removed.
        defer { changed() }
        try index.remove(removed)
        self.index = index
    }

    /// Imports the files of a family the app loaded, all of them or none.
    func installFamily(files: [URL], origin: String, license: String) throws {
        guard var index else { throw FontImportError.unavailableStorage }
        try index.installFamily(files: files, origin: origin, license: license, reader: reader)
        self.index = index
        changed()
    }

    /// Forgets why the last import or removal failed, once it was shown.
    public func clearFailure() { failure = nil }

    // MARK: Favorites and collections

    /// Whether any of the faces is a favorite.
    public func isFavorite(_ faces: [FontFace]) -> Bool {
        faces.contains { organization.favorites.contains($0.id) }
    }

    /// Makes faces favorites or removes them from the favorites.
    public func setFavorite(_ favorite: Bool, for faces: [FontFace]) {
        organize { try $0.setFavorite(favorite, for: faces) }
    }

    /// Adds an empty collection.
    /// - Returns: The collection, or `nil` if it couldn't be saved.
    @discardableResult
    public func createCollection(named name: String) -> FontCollection? {
        organize { try $0.createCollection(named: name) }
    }

    public func renameCollection(_ id: UUID, to name: String) {
        organize { try $0.renameCollection(id, to: name) }
    }

    /// Deletes a collection. Its fonts stay in the library.
    public func deleteCollection(_ id: UUID) {
        organize { try $0.deleteCollection(id) }
    }

    public func add(_ faces: [FontFace], toCollection id: UUID) {
        organize { try $0.add(faces, toCollection: id) }
    }

    public func remove(_ faces: [FontFace], fromCollection id: UUID) {
        organize { try $0.remove(faces, fromCollection: id) }
    }

    @discardableResult
    private func organize<Result>(_ change: (inout FontLibraryIndex) throws -> Result) -> Result? {
        guard var index else { return nil }
        do {
            let result = try change(&index)
            self.index = index
            organization = index.organization
            failure = nil
            return result
        } catch {
            failure = error.localizedDescription
            return nil
        }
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

    /// Where a face installed from Google Fonts came from.
    public func receipt(for face: FontFace) -> GoogleFontInstallReceipt? {
        store.flatMap { GoogleFontsInstaller(store: $0).receipt(for: face) }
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
        organization = index?.organization ?? FontOrganization()
        googleFontsVariants = index?.googleFontsVariants() ?? [:]
        #if canImport(CoreText)
        // Registered at launch too, so the views show each face in itself.
        if let index { FontPreviewRegistry.register(faces, in: index.store) }
        #endif
    }
}
#endif
