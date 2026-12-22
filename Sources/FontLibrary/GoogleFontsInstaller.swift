import Foundation

/// Where an installed Google Fonts face came from, kept next to the font.
///
/// It pins the digests of the font and its license as received. It never
/// contains an API key.
public struct GoogleFontInstallReceipt: Codable, Equatable, Sendable {
    public let formatVersion: Int
    public let provider: String
    public let family: String
    public let variant: String
    public let catalogVersion: String
    public let fontURL: String
    public let fontSHA256: String
    public let license: String
    public let licenseURL: String
    public let licenseSHA256: String
    public let installedAt: Date

    public init(
        formatVersion: Int, provider: String, family: String, variant: String, catalogVersion: String,
        fontURL: String, fontSHA256: String, license: String, licenseURL: String, licenseSHA256: String,
        installedAt: Date
    ) {
        self.formatVersion = formatVersion
        self.provider = provider
        self.family = family
        self.variant = variant
        self.catalogVersion = catalogVersion
        self.fontURL = fontURL
        self.fontSHA256 = fontSHA256
        self.license = license
        self.licenseURL = licenseURL
        self.licenseSHA256 = licenseSHA256
        self.installedAt = installedAt
    }
}

/// Why a downloaded face could not be installed.
public enum GoogleFontsInstallError: Error, LocalizedError, Equatable, Sendable {
    case familyMismatch
    case invalidFont
    case invalidReceipt

    public var errorDescription: String? {
        switch self {
        case .familyMismatch:
            "The downloaded font's internal family identity did not match the selected Google Fonts family."
        case .invalidFont:
            "This downloaded file was not a valid, supported local TrueType/OpenType font."
        case .invalidReceipt:
            "The verified font license or install receipt could not be stored."
        }
    }
}

/// Installs downloaded Google Fonts faces into a ``FontAssetStore``, with
/// their license and a receipt in its `Licenses` and `Manifests` folders.
public struct GoogleFontsInstaller: Sendable {
    public let store: FontAssetStore

    public init(store: FontAssetStore) {
        self.store = store
    }

    private static func isDigest(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { "0123456789abcdef".contains($0) }
    }

    /// The receipt of a face, if it was installed from Google Fonts and its
    /// license status still matches.
    public func receipt(for face: FontFace) -> GoogleFontInstallReceipt? {
        guard Self.isDigest(face.assetSHA256),
            let url = try? store.directory("Manifests").appendingPathComponent("\(face.assetSHA256).json"),
            let data = try? Data(contentsOf: url), data.count <= 8_192,
            let record = try? JSONDecoder().decode(GoogleFontInstallReceipt.self, from: data),
            record.formatVersion == 1, record.provider == "google-fonts",
            record.fontSHA256 == face.assetSHA256, face.licenseStatus == record.license
        else { return nil }
        return record
    }

    /// Whether a variant of a family is installed, with its font file.
    public func isInstalled(family: String, variant: String, faces: [FontFace]) -> Bool {
        faces.contains { face in
            guard let installed = receipt(for: face) else { return false }
            return installed.family == family && installed.variant == variant && store.containsAsset(of: face)
        }
    }

    /// An installed face of a family whose font file is in the store.
    public func installedFace(for family: String, faces: [FontFace]) -> FontFace? {
        faces.first { face in
            receipt(for: face)?.family == family && store.containsAsset(of: face)
        }
    }

    /// The license text a face was installed with, checked against its
    /// digest.
    public func licenseText(for face: FontFace) -> String? {
        guard let record = receipt(for: face), Self.isDigest(record.licenseSHA256),
            let url = try? store.directory("Licenses").appendingPathComponent("\(record.licenseSHA256).txt"),
            let bytes = try? Data(contentsOf: url), bytes.count <= GoogleFontsPolicy.maximumLicenseBytes,
            FontAssetStore.sha256(bytes) == record.licenseSHA256
        else { return nil }
        return String(data: bytes, encoding: .utf8)
    }

    /// Installs a downloaded face.
    ///
    /// It checks the font and that its internal family name matches, writes
    /// the license and the receipt, stores the font, and hands every face of
    /// the file to `persist` with its license status set. `persist` inserts
    /// new faces and updates ones the app already has. If anything fails,
    /// files this call wrote are deleted again.
    ///
    /// - Returns: The faces handed to `persist`.
    @discardableResult
    public func install(
        _ download: GoogleFontDownloadedFace, installedAt: Date = Date(),
        reader: FontFaceReader = FontFileReader.coreText,
        persist: ([FontFace]) throws -> Void
    ) throws -> [FontFace] {
        let data = download.fontData
        let faces: [FontFace]
        do {
            faces = try FontAssetStore.faces(
                in: data, extension: download.fileExtension,
                originalFileName: "Google Fonts · \(download.family) · \(download.variant) · \(download.version)",
                reader: reader)
        } catch {
            throw GoogleFontsInstallError.invalidFont
        }
        // Check the family inside the file before writing anything.
        guard faces.contains(where: { $0.familyName.localizedCaseInsensitiveCompare(download.family) == .orderedSame })
        else {
            throw GoogleFontsInstallError.familyMismatch
        }

        let fontHash = FontAssetStore.sha256(data)
        let licenseHash = FontAssetStore.sha256(download.license.bytes)
        let record = GoogleFontInstallReceipt(
            formatVersion: 1, provider: "google-fonts", family: download.family, variant: download.variant,
            catalogVersion: download.version, fontURL: download.fontURL.absoluteString, fontSHA256: fontHash,
            license: download.license.label, licenseURL: download.license.sourceURL.absoluteString,
            licenseSHA256: licenseHash, installedAt: installedAt)
        let fileManager = FileManager.default
        let licenseFile = try store.directory("Licenses").appendingPathComponent("\(licenseHash).txt")
        let receiptFile = try store.directory("Manifests").appendingPathComponent("\(fontHash).json")
        let existingLicense = fileManager.fileExists(atPath: licenseFile.path)
        let existingReceipt = fileManager.fileExists(atPath: receiptFile.path)

        // The license and receipt must be on disk before a face claims them.
        if existingLicense {
            guard let stored = try? Data(contentsOf: licenseFile), FontAssetStore.sha256(stored) == licenseHash else {
                throw GoogleFontsInstallError.invalidReceipt
            }
        } else {
            try download.license.bytes.write(to: licenseFile, options: .atomic)
        }
        if existingReceipt {
            guard let stored = try? Data(contentsOf: receiptFile),
                let previous = try? JSONDecoder().decode(GoogleFontInstallReceipt.self, from: stored),
                previous.fontSHA256 == fontHash, previous.licenseSHA256 == licenseHash,
                previous.family == record.family, previous.variant == record.variant,
                previous.provider == "google-fonts"
            else {
                throw GoogleFontsInstallError.invalidReceipt
            }
        } else {
            try JSONEncoder().encode(record).write(to: receiptFile, options: .atomic)
        }

        var assetExisted = true
        do {
            assetExisted = try store.writeAsset(data, extension: download.fileExtension)
            let licensed = faces.map { face -> FontFace in
                var face = face
                face.licenseStatus = download.license.label
                return face
            }
            try persist(licensed)
            return licensed
        } catch {
            if !assetExisted, let first = faces.first { try? store.removeAsset(fileName: first.assetFileName) }
            if !existingReceipt { try? fileManager.removeItem(at: receiptFile) }
            if !existingLicense { try? fileManager.removeItem(at: licenseFile) }
            throw error
        }
    }
}
