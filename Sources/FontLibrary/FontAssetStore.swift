// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// Why a font file could not be imported or read.
public enum FontImportError: Error, LocalizedError, Equatable, Sendable {
    case unavailableStorage
    case unsupportedFormat
    case oversizedFile
    case invalidFont
    case corruptedAsset

    public var errorDescription: String? {
        switch self {
        case .unavailableStorage: "The font library's storage location is unavailable."
        case .unsupportedFormat: "Only verified TrueType (.ttf) and OpenType (.otf) files can be imported."
        case .oversizedFile: "This font exceeds the 20 MB import limit."
        case .invalidFont: "Core Text could not read a valid font face from this file."
        case .corruptedAsset: "An existing stored font does not match its recorded SHA-256 digest."
        }
    }
}

/// A private, content-addressed folder of font files.
///
/// Each file is stored once, as `<sha256>.<ttf|otf>` in `Assets`. Importing
/// does not install a font in Font Book, register it system-wide, or say
/// anything about its license.
public struct FontAssetStore: Sendable {
    /// The largest font file the store accepts.
    public static let maximumImportBytes = 20 * 1024 * 1024

    /// The store's folder. It holds `Assets` and, for Google Fonts,
    /// `Licenses` and `Manifests`.
    public let root: URL

    /// A store in `root`, which is created when first needed.
    public init(root: URL) {
        self.root = root
    }

    /// A store in the user's Application Support folder, such as
    /// `forApplication("Reader/FontStudio")`.
    public static func forApplication(_ path: String, fileManager: FileManager = .default) throws -> FontAssetStore {
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw FontImportError.unavailableStorage
        }
        return FontAssetStore(root: support.appendingPathComponent(path, isDirectory: true))
    }

    /// A subfolder of the store, created if it doesn't exist.
    public func directory(_ name: String, fileManager: FileManager = .default) throws -> URL {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The folder of the font files.
    public func assetsDirectory() throws -> URL {
        try directory("Assets")
    }

    /// The SHA-256 of `data` as 64 lowercase hex digits.
    public static func sha256(_ data: Data) -> String {
        SHA256Digest.hex(of: data)
    }

    /// Whether `data` starts like a font file of that extension, to tell real
    /// SFNT bytes from another file renamed to `.ttf`. Core Text checks the
    /// rest of the structure.
    public static func hasSupportedHeader(_ data: Data, extension ext: String) -> Bool {
        guard data.count >= 12 else { return false }
        let prefix = data.prefix(4)
        switch ext.lowercased() {
        case "otf":
            return prefix.elementsEqual("OTTO".utf8)
        case "ttf":
            return prefix.elementsEqual([0, 1, 0, 0]) || prefix.elementsEqual("true".utf8)
        default:
            return false
        }
    }

    /// The asset file name for a digest and extension, or `nil` if either
    /// isn't valid. Only such names are ever read or written.
    public static func storedFileName(digest: String, extension ext: String) -> String? {
        guard digest.count == 64,
            digest.allSatisfy({ "0123456789abcdef".contains($0) }),
            ext == "ttf" || ext == "otf"
        else { return nil }
        return "\(digest).\(ext)"
    }

    /// The location of an asset file.
    ///
    /// - Throws: ``FontImportError/corruptedAsset`` if the name isn't one the
    ///   store would write, such as one with `..` in it.
    public func assetURL(fileName: String) throws -> URL {
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
            Self.storedFileName(digest: String(parts[0]), extension: String(parts[1])) == fileName
        else {
            throw FontImportError.corruptedAsset
        }
        return try assetsDirectory().appendingPathComponent(fileName)
    }

    /// Whether a face's font file is in the store.
    public func containsAsset(of face: FontFace, fileManager: FileManager = .default) -> Bool {
        (try? assetURL(fileName: face.assetFileName)).map { fileManager.fileExists(atPath: $0.path) } == true
    }

    /// Writes a font file under its digest. Writing a file that's already
    /// there changes nothing.
    ///
    /// - Returns: Whether the file was already in the store.
    /// - Throws: ``FontImportError/corruptedAsset`` if a stored file with that
    ///   name has other bytes.
    @discardableResult
    public func writeAsset(_ data: Data, extension ext: String, fileManager: FileManager = .default) throws -> Bool {
        let digest = Self.sha256(data)
        guard let fileName = Self.storedFileName(digest: digest, extension: ext.lowercased()) else {
            throw FontImportError.unsupportedFormat
        }
        let target = try assetURL(fileName: fileName)
        if fileManager.fileExists(atPath: target.path) {
            guard Self.sha256(try Data(contentsOf: target)) == digest else {
                throw FontImportError.corruptedAsset
            }
            return true
        }
        try data.write(to: target, options: .atomic)
        return false
    }

    /// Deletes a font file. Deleting a missing file is not an error.
    public func removeAsset(fileName: String, fileManager: FileManager = .default) throws {
        let url = try assetURL(fileName: fileName)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    /// The bytes of the faces' font files, each file once and checked against
    /// its digest, in the order the faces are given. Files that are missing or
    /// changed are left out.
    ///
    /// This is what a Typst compiler takes as its font list, such as
    /// `TypstProject(fonts:)` or `TypstFontSet(data:)` in Swift-Typst.
    public func fontData(for faces: [FontFace]) -> [Data] {
        var seen = Set<String>()
        var result: [Data] = []
        for face in faces where seen.insert(face.assetFileName).inserted {
            guard let url = try? assetURL(fileName: face.assetFileName),
                let data = try? Data(contentsOf: url),
                Self.sha256(data) == face.assetSHA256
            else { continue }
            result.append(data)
        }
        return result
    }
}
