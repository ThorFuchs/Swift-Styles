// SPDX-License-Identifier: Apache-2.0
// A folder of style files. An app keeps its own; apps that share a container can use a second one
// together. Nothing here watches, fetches or overwrites on its own: a newer version of a style is
// reported, and the host decides.
import DocumentStyles
import Foundation

/// The styles of a folder, one ``StyleDocument`` file each.
public struct StyleDocumentLibrary: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    /// How a style compares with the one of the same ID in the library.
    public enum Comparison: Equatable, Sendable {
        /// The library has no style with this ID.
        case unknown
        case same
        /// The other style was made from the version in the library, which has this revision.
        case newer(than: Int)
        /// The version in the library, which has this revision, was made from the other style.
        case older(than: Int)
        /// Neither is known to come from the other. Taking one loses the changes of the other. Also a version
        /// that is more than ``StyleDocument/maximumHistory`` saves away, or one from a file without a history.
        case diverged
    }

    /// The file of a style.
    public func url(of id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString.lowercased()).appendingPathExtension(StyleDocument.fileExtension)
    }

    private var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == StyleDocument.fileExtension }
    }

    /// The styles, sorted by name. ``unreadableFiles()`` lists the files it skips.
    public func styles() -> [StyleDocument] {
        files.compactMap { try? StyleDocument.decode(Data(contentsOf: $0)) }
            .sorted { ($0.name.lowercased(), $0.id.uuidString) < ($1.name.lowercased(), $1.id.uuidString) }
    }

    /// The names of the files that can't be read, for example because a later release wrote them.
    public func unreadableFiles() -> [String] {
        files.filter { (try? StyleDocument.decode(Data(contentsOf: $0))) == nil }.map(\.lastPathComponent).sorted()
    }

    /// The style with an ID, or `nil` if there is none. Throws when its file can't be read.
    public func style(_ id: UUID) throws -> StyleDocument? {
        let file = url(of: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try StyleDocument.decode(Data(contentsOf: file))
    }

    public func compare(_ style: StyleDocument) throws -> Comparison {
        guard let stored = try self.style(style.id) else { return .unknown }
        let (known, other) = try (stored.contentDigest(), style.contentDigest())
        if known == other { return .same }
        switch (style.history.contains(known), stored.history.contains(other)) {
        case (true, false): return .newer(than: stored.revision)
        case (false, true): return .older(than: stored.revision)
        case (false, false): return .diverged
        case (true, true):
            // One of them went back to an earlier content, so the revision has to tell.
            if style.revision == stored.revision { return .diverged }
            return style.revision > stored.revision ? .newer(than: stored.revision) : .older(than: stored.revision)
        }
    }

    /// Saves a style as its next revision, if the file is still the version the style started from.
    /// - Returns: The saved style.
    @discardableResult
    public func save(_ style: StyleDocument) throws -> StyleDocument {
        var saved = try style.validated()
        if let stored = try self.style(style.id) {
            guard stored.revision == style.revision, stored.history == style.history else {
                throw StyleDocumentError.revisionConflict(expected: style.revision, found: stored.revision)
            }
            saved = try saved.nextRevision(after: stored)
        } else {
            saved.revision += 1
        }
        try write(saved)
        return saved
    }

    /// Puts a style from elsewhere into the library with its ID and revision, so that a later version of it is
    /// recognized. A style that is already there and differs is replaced only with `replacing`.
    /// - Returns: How the style compared with the one in the library before.
    @discardableResult
    public func add(_ style: StyleDocument, replacing: Bool = false) throws -> Comparison {
        let style = try style.validated()
        let comparison = try compare(style)
        if comparison == .unknown || (replacing && comparison != .same) { try write(style) }
        return comparison
    }

    /// Removes a style. Documents that use it keep their own copy, if the host gave them one.
    public func remove(_ id: UUID) throws {
        let file = url(of: id)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    private func write(_ style: StyleDocument) throws {
        let data = try style.data()
        guard data.count <= StyleDocument.maximumBytes else { throw StyleDocumentError.tooLarge }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: url(of: style.id), options: .atomic)
    }
}

extension StyleStudioSession {
    /// A session for one style file. It has no other uses.
    public init(style: StyleDocument) {
        let id = style.id.uuidString.lowercased()
        self.init(document: id, project: style.name, usages: [id],
                  draft: StyleProjectDraft(sources: style.sources, baseRevision: style.revision))
    }
}

extension StyleDocumentLibrary {
    /// Saves the edits of a session on a style of the library, if nobody saved the style in between.
    @discardableResult
    public func apply(_ session: StyleStudioSession) throws -> StyleDocument {
        guard let id = UUID(uuidString: session.document), var style = try style(id) else {
            throw StyleLibrary.Failure.unknownDocument(session.document)
        }
        guard session.hasChanges else { return style }
        guard style.revision == session.draft.baseRevision else {
            throw StyleDocumentError.revisionConflict(expected: session.draft.baseRevision, found: style.revision)
        }
        style.sources = session.draft.sources
        return try save(style)
    }
}

extension StyleProjectDraft {
    /// Adds or replaces a font by its family name.
    public mutating func setFontFamily(_ selector: String, _ binding: FontFamilyBinding) throws {
        try setResource("families", selector, binding)
    }

    /// Adds or replaces a background color or gradient.
    public mutating func setFill(_ selector: String, _ binding: FillBinding) throws {
        try setResource("fills", selector, binding)
    }

    /// Adds or replaces a line.
    public mutating func setBorder(_ selector: String, _ binding: BorderBinding) throws {
        try setResource("borders", selector, binding)
    }

    /// Adds or replaces the colors of data series.
    public mutating func setPalette(_ selector: String, _ binding: PaletteBinding) throws {
        try setResource("palettes", selector, binding)
    }
}
