// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A family in the Google Fonts Developer API catalog.
///
/// A family that isn't installed is catalog data only: it is not a library
/// font and has no exact preview.
public struct GoogleFontFamily: Codable, Identifiable, Hashable, Sendable {
    public let family: String
    public let category: String
    public let variants: [String]
    public let subsets: [String]
    public let version: String?
    public let lastModified: String?
    public let files: [String: String]
    /// Google's subset font that holds only the glyphs of the family name.
    /// For menu previews only, never a face to typeset with.
    public let menu: String?

    public init(
        family: String, category: String, variants: [String], subsets: [String], version: String?,
        lastModified: String?, files: [String: String], menu: String?
    ) {
        self.family = family
        self.category = category
        self.variants = variants
        self.subsets = subsets
        self.version = version
        self.lastModified = lastModified
        self.files = files
        self.menu = menu
    }

    public var id: String { family }

    /// `regular` if the family has it, otherwise its first variant.
    public var preferredVariant: String {
        variants.contains("regular") ? "regular" : (variants.first ?? "")
    }
}

private struct GoogleFontsResponse: Decodable {
    let items: [GoogleFontFamily]
}

/// The license of a Google Fonts family, as published in google/fonts.
public struct GoogleFontLicense: Sendable {
    public let label: String
    public let sourceURL: URL
    public let bytes: Data

    public init(label: String, sourceURL: URL, bytes: Data) {
        self.label = label
        self.sourceURL = sourceURL
        self.bytes = bytes
    }
}

/// A downloaded face with its family's license.
public struct GoogleFontDownloadedFace: Sendable {
    public let family: String
    public let variant: String
    public let version: String
    public let fontURL: URL
    public let fontData: Data
    public let fileExtension: String
    public let license: GoogleFontLicense

    public init(
        family: String, variant: String, version: String, fontURL: URL, fontData: Data, fileExtension: String,
        license: GoogleFontLicense
    ) {
        self.family = family
        self.variant = variant
        self.version = version
        self.fontURL = fontURL
        self.fontData = fontData
        self.fileExtension = fileExtension
        self.license = license
    }
}

/// Why a Google Fonts request failed.
public enum GoogleFontsFailure: Error, LocalizedError, Equatable, Sendable {
    case missingKey
    case invalidKey
    case quota
    case catalogUnavailable
    case unexpectedResponse
    case invalidFontURL
    case unsupportedFontFormat
    case downloadTooLarge
    case licenseUnavailable
    case invalidLicense
    case keychainUnavailable

    public var errorDescription: String? {
        switch self {
        case .missingKey: "Connect your Google Fonts Developer API key to browse the live catalog."
        case .invalidKey:
            "Google rejected this API key. Check its restrictions and whether the Web Fonts Developer API is enabled."
        case .quota: "Google Fonts temporarily rejected the request because of a quota or rate limit."
        case .catalogUnavailable:
            "The Google Fonts catalog could not be refreshed. The offline snapshot remains available, if present."
        case .unexpectedResponse: "The font service returned an unexpected response."
        case .invalidFontURL: "The provider did not supply a trusted Google Fonts file URL."
        case .unsupportedFontFormat: "This font variant isn't a supported local TTF/OTF file."
        case .downloadTooLarge: "The provider's file exceeded the bounded download limit."
        case .licenseUnavailable:
            "The matching official Google Fonts family license was not found. No font was installed."
        case .invalidLicense: "The supplied family license could not be verified as an approved open font license."
        case .keychainUnavailable: "The API key could not be saved or read from the Keychain."
        }
    }
}

/// Which Google Fonts sources are trusted.
///
/// Google publishes each family's license in
/// `google/fonts/{ofl,apache,ufl}/{family-slug}`. A matching license must be
/// found before a face is downloaded into the library.
public enum GoogleFontsPolicy {
    public static let maximumCatalogBytes = 16 * 1024 * 1024
    public static let maximumLicenseBytes = 96 * 1024
    public static let maximumFontBytes = 20 * 1024 * 1024

    /// The family's folder name in google/fonts: lowercase ASCII letters and
    /// digits only.
    public static func familySlug(_ name: String) -> String? {
        let slug = name.lowercased().unicodeScalars
            .filter { (97...122).contains(Int($0.value)) || (48...57).contains(Int($0.value)) }
            .map { String($0) }.joined()
        guard slug.count >= 2, slug.count <= 90 else { return nil }
        return slug
    }

    /// The HTTPS URL of a font file on `fonts.gstatic.com`, or `nil` for any
    /// other URL.
    public static func fontURL(_ raw: String) -> URL? {
        // The API's own examples use http; upgrade only this exact host and
        // never accept another provider's URL.
        guard var parts = URLComponents(string: raw),
            ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
            parts.host?.lowercased() == "fonts.gstatic.com",
            parts.user == nil, parts.password == nil,
            parts.port == nil,
            parts.query == nil,
            parts.fragment == nil,
            parts.path.hasPrefix("/s/"),
            !parts.path.split(separator: "/").contains("..")
        else { return nil }
        parts.scheme = "https"
        guard let url = parts.url, ["ttf", "otf"].contains(url.pathExtension.lowercased()) else {
            return nil
        }
        return url
    }

    /// Where the family's license may be, with the license's name.
    public static func licenseCandidates(family: String) -> [(URL, String)] {
        guard let slug = familySlug(family) else { return [] }
        let candidates: [(String, String, String)] = [
            ("ofl", "OFL.txt", "SIL Open Font License 1.1"),
            ("apache", "LICENSE.txt", "Apache 2.0"),
            ("ufl", "UFL.txt", "Ubuntu Font Licence"),
        ]
        return candidates.compactMap { directory, file, label in
            URL(string: "https://raw.githubusercontent.com/google/fonts/main/\(directory)/\(slug)/\(file)")
                .map { ($0, label) }
        }
    }

    /// Whether `data` is the text of the named license.
    public static func verifiesLicense(_ data: Data, label: String) -> Bool {
        guard data.count > 100, data.count <= maximumLicenseBytes,
            let text = String(data: data, encoding: .utf8)
        else { return false }
        let lower = text.lowercased()
        switch label {
        case "SIL Open Font License 1.1":
            return lower.contains("sil open font license") && lower.contains("version 1.1")
        case "Apache 2.0":
            return lower.contains("apache license") && lower.contains("version 2.0")
        case "Ubuntu Font Licence":
            return lower.contains("ubuntu font licence") || lower.contains("ubuntu font license")
        default: return false
        }
    }
}

/// Never follows a redirect, so the API key can't be forwarded to another
/// host.
private final class GoogleFontsNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// The Google Fonts Developer API and google/fonts licenses.
public enum GoogleFontsAPI {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 50
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: GoogleFontsNoRedirect(), delegateQueue: nil)
    }()

    /// The families in a catalog response.
    public static func decodeCatalog(_ data: Data) throws -> [GoogleFontFamily] {
        guard data.count <= GoogleFontsPolicy.maximumCatalogBytes else {
            throw GoogleFontsFailure.catalogUnavailable
        }
        guard let decoded = try? JSONDecoder().decode(GoogleFontsResponse.self, from: data),
            !decoded.items.isEmpty, decoded.items.count <= 12_000
        else {
            throw GoogleFontsFailure.unexpectedResponse
        }
        return decoded.items
    }

    /// Fetches the whole catalog, sorted by name.
    public static func catalog(apiKey: String) async throws -> [GoogleFontFamily] {
        guard !apiKey.isEmpty else { throw GoogleFontsFailure.missingKey }
        var parts = URLComponents(string: "https://www.googleapis.com/webfonts/v1/webfonts")!
        parts.queryItems = [URLQueryItem(name: "key", value: apiKey), URLQueryItem(name: "sort", value: "alpha")]
        guard let url = parts.url else { throw GoogleFontsFailure.unexpectedResponse }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Don't pass on URLSession's error: its URL contains the key.
            throw GoogleFontsFailure.catalogUnavailable
        }
        guard let http = response as? HTTPURLResponse, http.url?.host == "www.googleapis.com" else {
            throw GoogleFontsFailure.unexpectedResponse
        }
        if http.statusCode == 400 || http.statusCode == 401 || http.statusCode == 403 {
            throw GoogleFontsFailure.invalidKey
        }
        if http.statusCode == 429 { throw GoogleFontsFailure.quota }
        guard http.statusCode == 200, data.count <= GoogleFontsPolicy.maximumCatalogBytes else {
            throw GoogleFontsFailure.catalogUnavailable
        }
        return try decodeCatalog(data)
    }

    /// Downloads to a temporary file rather than buffering whatever the
    /// server sends, then reads at most `maximum` bytes.
    static func boundedData(from url: URL, maximum: Int, notFoundAllowed: Bool = false) async throws -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let localURL: URL
        let response: URLResponse
        do {
            (localURL, response) = try await session.download(for: request)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: localURL) }
        guard let http = response as? HTTPURLResponse, http.url?.host == url.host, http.url?.scheme == "https" else {
            throw GoogleFontsFailure.unexpectedResponse
        }
        if notFoundAllowed && http.statusCode == 404 { return nil }
        guard http.statusCode == 200 else { throw GoogleFontsFailure.unexpectedResponse }
        if response.expectedContentLength > Int64(maximum) { throw GoogleFontsFailure.downloadTooLarge }
        let attributes = try FileManager.default.attributesOfItem(atPath: localURL.path)
        guard let size = (attributes[.size] as? NSNumber)?.intValue ?? attributes[.size] as? Int, size <= maximum
        else {
            throw GoogleFontsFailure.downloadTooLarge
        }
        return try Data(contentsOf: localURL)
    }

    /// The family's license from google/fonts.
    public static func license(for family: GoogleFontFamily) async throws -> GoogleFontLicense {
        for (url, label) in GoogleFontsPolicy.licenseCandidates(family: family.family) {
            guard
                let bytes = try await boundedData(
                    from: url, maximum: GoogleFontsPolicy.maximumLicenseBytes, notFoundAllowed: true)
            else { continue }
            guard GoogleFontsPolicy.verifiesLicense(bytes, label: label) else {
                throw GoogleFontsFailure.invalidLicense
            }
            return GoogleFontLicense(label: label, sourceURL: url, bytes: bytes)
        }
        throw GoogleFontsFailure.licenseUnavailable
    }

    /// Downloads one face, after its family's license.
    public static func download(family: GoogleFontFamily, variant: String) async throws -> GoogleFontDownloadedFace {
        guard family.variants.contains(variant), let raw = family.files[variant],
            let fontURL = GoogleFontsPolicy.fontURL(raw)
        else {
            throw GoogleFontsFailure.invalidFontURL
        }
        let license = try await license(for: family)
        guard let fontData = try await boundedData(from: fontURL, maximum: GoogleFontsPolicy.maximumFontBytes),
            !fontData.isEmpty
        else {
            throw GoogleFontsFailure.unexpectedResponse
        }
        return GoogleFontDownloadedFace(
            family: family.family, variant: variant, version: family.version ?? "unknown", fontURL: fontURL,
            fontData: fontData, fileExtension: fontURL.pathExtension.lowercased(), license: license)
    }
}

/// The last fetched catalog, kept as a disposable cache file. It never
/// contains the API key.
public struct GoogleFontsCatalogCache: Sendable {
    private struct Snapshot: Codable {
        let fetchedAt: Date
        let items: [GoogleFontFamily]
    }

    /// The cache file.
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// A cache in the user's Caches folder, such as
    /// `forApplication("Reader/FontStudio")`.
    public static func forApplication(_ path: String) throws -> GoogleFontsCatalogCache {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw GoogleFontsFailure.catalogUnavailable
        }
        return GoogleFontsCatalogCache(
            url: caches.appendingPathComponent(path, isDirectory: true)
                .appendingPathComponent("google-fonts-catalog.json"))
    }

    /// When the cached catalog was fetched, and its families.
    public func load() -> (Date, [GoogleFontFamily])? {
        guard let data = try? Data(contentsOf: url), data.count <= GoogleFontsPolicy.maximumCatalogBytes,
            let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
            !snapshot.items.isEmpty
        else { return nil }
        return (snapshot.fetchedAt, snapshot.items)
    }

    /// Replaces the cached catalog.
    public func save(_ items: [GoogleFontFamily], fetchedAt: Date = Date()) throws {
        let data = try JSONEncoder().encode(Snapshot(fetchedAt: fetchedAt, items: items))
        guard data.count <= GoogleFontsPolicy.maximumCatalogBytes else {
            throw GoogleFontsFailure.catalogUnavailable
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
