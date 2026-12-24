import Foundation

/// Why a page style wasn't saved. The file stays as it was.
public enum PageStyleLibraryError: Error, Equatable, Sendable {
    /// Built-in page styles are never written. Save a copy.
    case builtin
    /// Someone else saved the style first.
    case revisionConflict(expected: Int, found: Int)
    /// The style's file can't be read, for example because a later release
    /// wrote it.
    case unreadableFile(String)
}

/// The user's page styles, one JSON file each in a folder, next to the
/// built-in ones.
public struct PageStyleLibrary: Sendable {
    /// The folder of the page style files.
    public let root: URL

    public init(root: URL) { self.root = root }

    /// The library in the app's Application Support folder, such as
    /// `Reader/Page Styles`.
    public static func forApplication(_ path: String, fileManager: FileManager = .default) throws -> PageStyleLibrary {
        let support = try fileManager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return PageStyleLibrary(root: support.appendingPathComponent(path, isDirectory: true))
    }

    /// The file of a personal page style.
    public func url(of id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString.lowercased() + ".json")
    }

    private var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    /// The personal page styles, sorted by name. ``unreadableFiles()`` lists
    /// the files it skips.
    public func personalStyles() -> [PageStyle] {
        files.compactMap { try? PageStyle.decode(Data(contentsOf: $0)) }
            .filter { $0.origin == .personal }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The names of the files that aren't valid page styles.
    public func unreadableFiles() -> [String] {
        files.filter { (try? PageStyle.decode(Data(contentsOf: $0))) == nil }.map(\.lastPathComponent).sorted()
    }

    /// The built-in page styles, then the personal ones.
    public func allStyles() -> [PageStyle] { BuiltinPageStyles.all + personalStyles() }

    /// The page style with an ID, built-in or personal.
    public func style(_ id: UUID) -> PageStyle? {
        BuiltinPageStyles.all.first { $0.id == id } ?? (try? PageStyle.decode(Data(contentsOf: url(of: id))))
    }

    /// The page style a document names, by ID or by name (ignoring case),
    /// built-in or personal.
    public func style(named name: String?) -> PageStyle? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        if let id = UUID(uuidString: name) { return style(id) }
        return allStyles().first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Saves a personal page style as its next revision, if the file still
    /// has the revision the style started from.
    /// - Returns: The saved style.
    @discardableResult
    public func save(_ style: PageStyle) throws -> PageStyle {
        guard style.origin == .personal, !BuiltinPageStyles.all.contains(where: { $0.id == style.id }) else {
            throw PageStyleLibraryError.builtin
        }
        var saved = try style.validated()
        let file = url(of: style.id)
        if FileManager.default.fileExists(atPath: file.path) {
            guard let stored = try? PageStyle.decode(Data(contentsOf: file)) else {
                throw PageStyleLibraryError.unreadableFile(file.lastPathComponent)
            }
            guard stored.revision == style.revision else {
                throw PageStyleLibraryError.revisionConflict(expected: style.revision, found: stored.revision)
            }
        }
        saved.revision += 1
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try saved.jsonData().write(to: file, options: .atomic)
        return saved
    }

    /// Removes a personal page style.
    public func remove(_ id: UUID) throws {
        let file = url(of: id)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    /// Adds a page style from a JSON file. One whose ID is already in the
    /// library, or a built-in one, comes in as a copy.
    /// - Returns: The saved style.
    @discardableResult
    public func importStyle(at file: URL) throws -> PageStyle {
        var style = try PageStyle.decode(Data(contentsOf: file))
        let isTaken =
            style.origin == .builtin || BuiltinPageStyles.all.contains { $0.id == style.id }
            || FileManager.default.fileExists(atPath: url(of: style.id).path)
        if isTaken { style = style.customizedCopy(name: style.name) }
        style.revision = 0
        return try save(style)
    }
}
