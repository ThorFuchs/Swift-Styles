import Foundation

#if canImport(CoreText)
import CoreGraphics
import CoreText
#endif

/// An exact face to analyze: a library font file or an installed system
/// font.
public struct FontDetailFace: Identifiable, Hashable, Sendable {
    public let id: String
    public let family: String
    public let postScriptName: String
    public let style: String
    /// The library's font file, or `nil` for a system font.
    public let localURL: URL?
    /// The digest the library's file must have.
    public let sha256: String?

    public init(
        id: String, family: String, postScriptName: String, style: String, localURL: URL?, sha256: String?
    ) {
        self.id = id
        self.family = family
        self.postScriptName = postScriptName
        self.style = style
        self.localURL = localURL
        self.sha256 = sha256
    }

    /// The analysis target for a library face, or `nil` if its asset name
    /// isn't valid.
    public init?(_ face: FontFace, in store: FontAssetStore) {
        guard let url = try? store.assetURL(fileName: face.assetFileName) else { return nil }
        self.init(
            id: face.id, family: face.familyName, postScriptName: face.postScriptName, style: face.styleName,
            localURL: url, sha256: face.assetSHA256)
    }

    public var isManaged: Bool { localURL != nil }

    /// Identifies an analysis result for caching.
    public var analysisKey: String {
        "\(id)|\(postScriptName)|\(sha256 ?? "system")|unicode18"
    }

    /// The library faces of a family as analysis targets, sorted by style.
    public static func libraryFaces(family: String, in faces: [FontFace], store: FontAssetStore) -> [FontDetailFace] {
        faces.filter { $0.familyName == family }
            .compactMap { FontDetailFace($0, in: store) }
            .sorted { $0.style.localizedStandardCompare($1.style) == .orderedAscending }
    }
}

/// What a face covers and measures.
///
/// A Unicode scalar is not a glyph ID, a shaped cluster or a grapheme. Glyphs
/// without a Unicode mapping are not listed.
public struct FontDetailSnapshot: Sendable {
    public let faceID: String
    public let postScriptName: String
    public let coveredScalars: [UInt32]
    public let bmpGlyphIDs: [UInt32: UInt16]
    public let totalGlyphCount: Int
    public let ascent: Double
    public let descent: Double
    public let leading: Double
    public let xHeight: Double
    public let capHeight: Double
    public let unitsPerEm: UInt32
    public let supportedLanguages: [String]

    public var encodedScalarCount: Int { coveredScalars.count }

    public func glyphID(for scalar: UInt32) -> UInt16? {
        bmpGlyphIDs[scalar]
    }
}

/// Why a face could not be analyzed.
public enum FontDetailAnalysisFailure: Error, LocalizedError, Equatable, Sendable {
    case missingFont
    case invalidFont
    case mismatchedFace
    case invalidAssetDigest
    case resourceTooLarge
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .missingFont: "The selected font is not available on this device."
        case .invalidFont: "Core Text could not read the selected font."
        case .mismatchedFace: "The file does not contain the requested exact PostScript face."
        case .invalidAssetDigest: "The stored font bytes do not match the recorded SHA-256."
        case .resourceTooLarge: "The font exceeds the permitted local analysis size."
        case .unsupportedPlatform: "Font analysis needs Core Text."
        }
    }
}

/// Reads coverage and metrics with Core Text.
public enum FontDetailAnalyzer {
    /// Analyzes a face. Run it off the main actor: it scans every Unicode
    /// scalar and checks for cancellation as it goes.
    public static func analyze(_ face: FontDetailFace) async throws -> FontDetailSnapshot {
        var data: Data?
        if let url = face.localURL {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw FontDetailAnalysisFailure.missingFont
            }
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let bytes = (attributes[.size] as? NSNumber)?.intValue ?? attributes[.size] as? Int,
                bytes > FontAssetStore.maximumImportBytes
            {
                throw FontDetailAnalysisFailure.resourceTooLarge
            }
            let contents = try Data(contentsOf: url)
            guard contents.count <= FontAssetStore.maximumImportBytes else {
                throw FontDetailAnalysisFailure.resourceTooLarge
            }
            if let digest = face.sha256, FontAssetStore.sha256(contents) != digest {
                throw FontDetailAnalysisFailure.invalidAssetDigest
            }
            data = contents
        }
        #if canImport(CoreText)
        return try analyze(face, data: data)
        #else
        _ = data
        throw FontDetailAnalysisFailure.unsupportedPlatform
        #endif
    }

    #if canImport(CoreText)
    private static func analyze(_ face: FontDetailFace, data: Data?) throws -> FontDetailSnapshot {
        let font: CTFont
        if let data {
            guard let provider = CGDataProvider(data: data as CFData), let graphics = CGFont(provider) else {
                throw FontDetailAnalysisFailure.invalidFont
            }
            font = CTFontCreateWithGraphicsFont(graphics, 32, nil, nil)
        } else {
            // By exact PostScript name: Core Text would otherwise quietly
            // substitute LastResort.
            font = CTFontCreateWithName(face.postScriptName as CFString, 32, nil)
        }
        guard (CTFontCopyPostScriptName(font) as String) == face.postScriptName else {
            throw FontDetailAnalysisFailure.mismatchedFace
        }
        let charset = CTFontCopyCharacterSet(font)
        var covered: [UInt32] = []
        var bmpGlyphs: [UInt32: UInt16] = [:]
        covered.reserveCapacity(3_000)
        // The cmap covers nominal mappings, not ligatures or unmapped
        // glyphs.
        for code in UInt32(0)..<0x110000 {
            if code & 0x0FFF == 0 { try Task.checkCancellation() }
            guard CFCharacterSetIsLongCharacterMember(charset, code) else { continue }
            covered.append(code)
            if code <= 0xFFFF && !(0xD800...0xDFFF).contains(code) {
                var input = UniChar(code)
                var glyph = CGGlyph(0)
                _ = CTFontGetGlyphsForCharacters(font, &input, &glyph, 1)
                if glyph != 0 { bmpGlyphs[code] = glyph }
            }
        }
        let languages = (CTFontCopySupportedLanguages(font) as? [String]) ?? []
        return FontDetailSnapshot(
            faceID: face.id, postScriptName: face.postScriptName, coveredScalars: covered,
            bmpGlyphIDs: bmpGlyphs, totalGlyphCount: CTFontGetGlyphCount(font),
            ascent: Double(CTFontGetAscent(font)), descent: Double(CTFontGetDescent(font)),
            leading: Double(CTFontGetLeading(font)), xHeight: Double(CTFontGetXHeight(font)),
            capHeight: Double(CTFontGetCapHeight(font)), unitsPerEm: UInt32(CTFontGetUnitsPerEm(font)),
            supportedLanguages: languages)
    }
    #endif
}
