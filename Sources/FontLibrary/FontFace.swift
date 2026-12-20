import Foundation

/// One face of a font file in the library.
///
/// The library keeps font bytes in its asset folder, named by their SHA-256.
/// A face only points to that file; where an app keeps the face records, such
/// as in SwiftData, is up to the app.
public struct FontFace: Identifiable, Hashable, Codable, Sendable {
    /// `"<sha256>:<PostScript name>"`, unique across the library.
    public var id: String
    /// The family name, such as `Literata`.
    public var familyName: String
    /// The PostScript name, such as `Literata-Regular`.
    public var postScriptName: String
    /// The style name, such as `Regular` or `Bold Italic`.
    public var styleName: String
    /// The SHA-256 of the font file, as 64 lowercase hex digits.
    public var assetSHA256: String
    /// The file name in the asset folder: `<sha256>.ttf` or `<sha256>.otf`.
    public var assetFileName: String
    /// The size of the font file in bytes.
    public var byteCount: Int
    /// The name of the file the face was imported from.
    public var originalFileName: String
    /// The verified license, such as `SIL Open Font License 1.1`, or
    /// ``notVerified``.
    public var licenseStatus: String

    /// The license status of a face whose license nobody checked.
    public static let notVerified = "Not verified"

    public init(
        id: String, familyName: String, postScriptName: String, styleName: String,
        assetSHA256: String, assetFileName: String, byteCount: Int, originalFileName: String,
        licenseStatus: String = FontFace.notVerified
    ) {
        self.id = id
        self.familyName = familyName
        self.postScriptName = postScriptName
        self.styleName = styleName
        self.assetSHA256 = assetSHA256
        self.assetFileName = assetFileName
        self.byteCount = byteCount
        self.originalFileName = originalFileName
        self.licenseStatus = licenseStatus
    }

    /// The identifier of a face in a font file.
    public static func id(sha256: String, postScriptName: String) -> String {
        "\(sha256):\(postScriptName)"
    }
}
