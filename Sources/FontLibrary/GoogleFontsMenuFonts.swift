import Foundation

/// The small fonts Google offers to show a family's name in itself.
///
/// Each holds only the characters of the family name, so it can stand in for
/// the family in a list but never for the full font. They are kept in the
/// store's `MenuFonts` folder, apart from the library's fonts.
public struct GoogleFontsMenuFonts: Sendable {
    /// The largest menu font that is accepted.
    public static let maximumBytes = 384 * 1024

    public let store: FontAssetStore

    public init(store: FontAssetStore) {
        self.store = store
    }

    /// The file name for a family's menu font, or `nil` if the catalog names
    /// none from a trusted source. It changes with the source's address.
    public static func fileName(for family: GoogleFontFamily) -> String? {
        guard let menu = family.menu, let url = GoogleFontsPolicy.fontURL(menu) else { return nil }
        let key = FontAssetStore.sha256(Data("GoogleMenuPreview:v2\0\(family.family)\0\(menu)".utf8))
        return "\(key).\(url.pathExtension.lowercased())"
    }

    /// The menu font of a family if it was fetched before.
    public func stored(for family: GoogleFontFamily) -> Data? {
        guard let url = url(for: family), let data = try? Data(contentsOf: url), Self.isUsable(data, at: url) else {
            return nil
        }
        return data
    }

    /// The menu font of a family, fetched from Google the first time. Needs
    /// no API key.
    public func font(for family: GoogleFontFamily) async -> Data? {
        if let data = stored(for: family) { return data }
        guard let menu = family.menu, let source = GoogleFontsPolicy.fontURL(menu),
            let data = try? await GoogleFontsAPI.boundedData(from: source, maximum: Self.maximumBytes),
            Self.isUsable(data, at: source)
        else { return nil }
        if let url = url(for: family) { try? data.write(to: url, options: .atomic) }
        return data
    }

    private static func isUsable(_ data: Data, at url: URL) -> Bool {
        data.count <= maximumBytes && FontAssetStore.hasSupportedHeader(data, extension: url.pathExtension)
    }

    private func url(for family: GoogleFontFamily) -> URL? {
        guard let name = Self.fileName(for: family), var folder = try? store.directory("MenuFonts") else { return nil }
        #if canImport(Darwin)
        // They can be fetched again, so they don't belong in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        #endif
        return folder.appendingPathComponent(name)
    }
}
