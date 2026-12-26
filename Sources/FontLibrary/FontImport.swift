import Foundation

#if canImport(CoreText)
import CoreText
#endif

/// The names of one face in a font file.
public struct FontFaceName: Hashable, Sendable {
    public var postScriptName: String
    public var familyName: String
    public var styleName: String

    public init(postScriptName: String, familyName: String, styleName: String) {
        self.postScriptName = postScriptName
        self.familyName = familyName
        self.styleName = styleName
    }
}

/// Reads the faces of a font file: `nil` if it isn't a valid font.
public typealias FontFaceReader = @Sendable (Data) -> [FontFaceName]?

/// Font file reading with Core Text.
public enum FontFileReader {
    /// The faces Core Text finds in `data`, or `nil` if it finds none. On
    /// platforms without Core Text it always returns `nil`.
    public static let coreText: FontFaceReader = { data in
        #if canImport(CoreText)
        guard
            let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData)
                as? [CTFontDescriptor],
            !descriptors.isEmpty
        else { return nil }
        let names = descriptors.compactMap { descriptor -> FontFaceName? in
            guard
                let postScript = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
                let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String,
                !postScript.isEmpty, !family.isEmpty
            else { return nil }
            let style = (CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String) ?? "Regular"
            return FontFaceName(postScriptName: postScript, familyName: family, styleName: style)
        }
        return names.isEmpty ? nil : names
        #else
        return nil
        #endif
    }
}

extension FontAssetStore {
    /// Checks font bytes and lists the faces in them, without writing
    /// anything.
    ///
    /// - Throws: ``FontImportError/unsupportedFormat``,
    ///   ``FontImportError/oversizedFile`` or ``FontImportError/invalidFont``.
    public static func faces(
        in data: Data, extension ext: String, originalFileName: String,
        reader: FontFaceReader = FontFileReader.coreText
    ) throws -> [FontFace] {
        let ext = ext.lowercased()
        guard ext == "ttf" || ext == "otf" else { throw FontImportError.unsupportedFormat }
        guard data.count <= maximumImportBytes else { throw FontImportError.oversizedFile }
        guard hasSupportedHeader(data, extension: ext), let names = reader(data), !names.isEmpty else {
            throw FontImportError.invalidFont
        }
        let digest = sha256(data)
        guard let fileName = storedFileName(digest: digest, extension: ext) else {
            throw FontImportError.corruptedAsset
        }
        return names.map { name in
            FontFace(
                id: FontFace.id(sha256: digest, postScriptName: name.postScriptName),
                familyName: name.familyName, postScriptName: name.postScriptName, styleName: name.styleName,
                assetSHA256: digest, assetFileName: fileName, byteCount: data.count,
                originalFileName: originalFileName)
        }
    }

    /// Imports font bytes: stores the file and hands the new faces to
    /// `persist`, which saves them wherever the app keeps its records.
    ///
    /// Faces whose identifiers are in `knownFaceIDs` are skipped, so
    /// importing a file twice has no effect. If `persist` throws, a file this
    /// call wrote is deleted again and the error is rethrown.
    ///
    /// - Returns: The new faces, empty if there were none.
    @discardableResult
    public func importFont(
        _ data: Data, extension ext: String, originalFileName: String,
        knownFaceIDs: Set<String>,
        reader: FontFaceReader = FontFileReader.coreText,
        persist: ([FontFace]) throws -> Void
    ) throws -> [FontFace] {
        let faces = try Self.faces(in: data, extension: ext, originalFileName: originalFileName, reader: reader)
            .filter { !knownFaceIDs.contains($0.id) }
        guard let first = faces.first else { return [] }
        let existed = try writeAsset(data, extension: ext)
        do {
            try persist(faces)
        } catch {
            if !existed { try? removeAsset(fileName: first.assetFileName) }
            throw error
        }
        return faces
    }

    /// Imports a font file the user chose, such as from a file importer.
    /// The file itself is only read.
    @discardableResult
    public func importFile(
        at sourceURL: URL, knownFaceIDs: Set<String>,
        reader: FontFaceReader = FontFileReader.coreText,
        persist: ([FontFace]) throws -> Void
    ) throws -> [FontFace] {
        #if canImport(Darwin)
        let granted = sourceURL.startAccessingSecurityScopedResource()
        defer { if granted { sourceURL.stopAccessingSecurityScopedResource() } }
        #endif
        let ext = sourceURL.pathExtension.lowercased()
        guard ext == "ttf" || ext == "otf" else { throw FontImportError.unsupportedFormat }
        let attributes = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
        if let size = (attributes[.size] as? NSNumber)?.intValue ?? attributes[.size] as? Int,
            size > Self.maximumImportBytes
        {
            throw FontImportError.oversizedFile
        }
        let data = try Data(contentsOf: sourceURL)
        return try importFont(
            data, extension: ext, originalFileName: sourceURL.lastPathComponent,
            knownFaceIDs: knownFaceIDs, reader: reader, persist: persist)
    }
}

#if canImport(CoreText)
/// Makes library fonts usable by name in this process, for previews in
/// the app's own views. Other processes, such as WebKit's, don't see them.
@MainActor
public enum FontPreviewRegistry {
    private static var registered: Set<String> = []

    /// Registers the faces' font files for this process.
    public static func register(_ faces: [FontFace], in store: FontAssetStore) {
        for face in faces where !registered.contains(face.assetFileName) {
            guard let url = try? store.assetURL(fileName: face.assetFileName),
                FileManager.default.fileExists(atPath: url.path)
            else { continue }
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) || isUsable(face.postScriptName) {
                registered.insert(face.assetFileName)
            }
        }
    }

    /// Withdraws the faces' font files from this process, such as before
    /// they are deleted.
    public static func unregister(_ faces: [FontFace], in store: FontAssetStore) {
        for name in Set(faces.map(\.assetFileName)) where registered.contains(name) {
            guard let url = try? store.assetURL(fileName: name) else { continue }
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            registered.remove(name)
        }
    }

    /// Whether the face's file is in the store and its font can be used
    /// by name.
    public static func isAvailable(_ face: FontFace, in store: FontAssetStore) -> Bool {
        store.containsAsset(of: face) && isUsable(face.postScriptName)
    }

    /// Whether Core Text finds exactly this PostScript name, rather than
    /// a substitute.
    public static func isUsable(_ postScriptName: String) -> Bool {
        let font = CTFontCreateWithName(postScriptName as CFString, 14, nil)
        return (CTFontCopyPostScriptName(font) as String) == postScriptName
    }
}
#endif
