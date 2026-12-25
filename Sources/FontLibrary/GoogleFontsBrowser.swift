import Foundation

/// Searching the Google Fonts catalog and naming its variants.
public enum GoogleFontsBrowser {
    /// The catalog's categories, in the order the browser offers them.
    public static let categories = ["serif", "sans-serif", "display", "handwriting", "monospace"]

    /// How long a cached catalog is used before it is fetched again.
    public static let catalogLifetime: TimeInterval = 7 * 24 * 60 * 60

    /// The families whose name contains `query`, optionally of one
    /// category. Families whose name starts with the query come first.
    public static func search(
        _ families: [GoogleFontFamily], query: String, category: String? = nil
    ) -> [GoogleFontFamily] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = families.filter { family in
            (category == nil || family.category == category)
                && (needle.isEmpty || family.family.localizedStandardContains(needle))
        }
        guard !needle.isEmpty else { return matching }
        let prefixed = matching.filter { $0.family.lowercased().hasPrefix(needle.lowercased()) }
        let rest = matching.filter { !$0.family.lowercased().hasPrefix(needle.lowercased()) }
        return prefixed + rest
    }

    /// A variant such as `700italic` as a style name: "Bold Italic".
    public static func title(of variant: String) -> String {
        let italic = variant.hasSuffix("italic")
        let weightText = variant.replacingOccurrences(of: "italic", with: "")
        let weight = weightText.isEmpty || weightText == "regular" ? 400 : Int(weightText) ?? 400
        let names = [
            100: "Thin", 200: "Extra Light", 300: "Light", 400: "Regular", 500: "Medium",
            600: "Semi Bold", 700: "Bold", 800: "Extra Bold", 900: "Black",
        ]
        let name = names[weight] ?? "\(weight)"
        if italic { return weight == 400 ? "Italic" : "\(name) Italic" }
        return name
    }

    /// The variants in reading order: by weight, upright before italic.
    public static func sortedVariants(_ variants: [String]) -> [String] {
        func key(_ variant: String) -> (Int, Int) {
            let italic = variant.hasSuffix("italic")
            let weightText = variant.replacingOccurrences(of: "italic", with: "")
            let weight = weightText.isEmpty || weightText == "regular" ? 400 : Int(weightText) ?? 400
            return (weight, italic ? 1 : 0)
        }
        return variants.sorted { key($0) < key($1) }
    }

    /// Whether a cached catalog fetched at `date` is still fresh at `now`.
    public static func isFresh(fetchedAt date: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(date) < catalogLifetime && date <= now
    }
}

extension FontLibraryIndex {
    /// Installs a downloaded Google Fonts face: font, license and receipt in
    /// the store, faces in the index. Faces already in the index are updated
    /// with their license.
    /// - Parameter reader: Reads the faces of a font; Core Text by default.
    /// - Returns: The faces of the file.
    @discardableResult
    public mutating func install(
        _ download: GoogleFontDownloadedFace, reader: @escaping FontFaceReader = FontFileReader.coreText
    ) throws -> [FontFace] {
        let current = faces
        var saved = current
        let installed = try GoogleFontsInstaller(store: store).install(download, reader: reader) { licensed in
            let ids = Set(licensed.map(\.id))
            saved = current.filter { !ids.contains($0.id) } + licensed
            try save(saved)
        }
        faces = Self.sorted(saved)
        recordAdded(installed)
        return installed
    }

    /// The Google Fonts variants of `family` that are installed.
    public func installedVariants(of family: GoogleFontFamily) -> Set<String> {
        let installer = GoogleFontsInstaller(store: store)
        return Set(family.variants.filter { installer.isInstalled(family: family.family, variant: $0, faces: faces) })
    }

    /// Every installed Google Fonts variant, by family, read once from the
    /// receipts.
    public func googleFontsVariants() -> [String: Set<String>] {
        let installer = GoogleFontsInstaller(store: store)
        var result: [String: Set<String>] = [:]
        for face in faces {
            guard let receipt = installer.receipt(for: face), store.containsAsset(of: face) else { continue }
            result[receipt.family, default: []].insert(receipt.variant)
        }
        return result
    }

    /// The license a face was installed with from Google Fonts, if any.
    public func licenseText(for face: FontFace) -> String? {
        GoogleFontsInstaller(store: store).licenseText(for: face)
    }
}
