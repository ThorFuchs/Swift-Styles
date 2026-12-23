// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// The user's themes, one JSON file each in a folder, next to the built-in
/// ones. Built-in themes are never written; editing one saves a personal
/// copy.
public struct ThemeLibrary: Sendable {
    /// The folder of the theme files.
    public let root: URL

    public init(root: URL) { self.root = root }

    /// The library in the app's Application Support folder, such as
    /// `Reader/Themes`.
    public static func forApplication(_ path: String, fileManager: FileManager = .default) throws -> ThemeLibrary {
        let support = try fileManager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return ThemeLibrary(root: support.appendingPathComponent(path, isDirectory: true))
    }

    /// The file of a personal theme.
    public func url(of id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString.lowercased() + ".json")
    }

    /// The personal themes, sorted by name. Files that aren't valid themes
    /// are skipped.
    public func personalThemes() -> [StyleTheme] {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return
            files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? StyleTheme.decode(Data(contentsOf: $0)) }
            .filter { !$0.isBuiltin }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The built-in themes, then the personal ones.
    public func allThemes() -> [StyleTheme] { BuiltinThemes.all + personalThemes() }

    /// The theme with an ID, built-in or personal.
    public func theme(_ id: UUID) -> StyleTheme? {
        if let builtin = BuiltinThemes.theme(id) { return builtin }
        return try? StyleTheme.decode(Data(contentsOf: url(of: id)))
    }

    /// The theme a document names, by ID or by name (ignoring case),
    /// built-in or personal; `nil` if there is none or `name` is `nil`.
    public func theme(named name: String?) -> StyleTheme? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        if let id = UUID(uuidString: name), let theme = theme(id) { return theme }
        return (allThemes() + BuiltinThemes.readerPresets).first {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// Saves a personal theme as its next revision.
    /// - Returns: The saved theme.
    @discardableResult
    public func save(_ theme: StyleTheme) throws -> StyleTheme {
        guard !theme.isBuiltin, BuiltinThemes.theme(theme.id) == nil else {
            throw StyleThemeError.invalidIdentity
        }
        var saved = try theme.validated()
        saved.revision += 1
        saved.formatVersion = max(StyleTheme.baselineFormatVersion, saved.requiredFormatVersion)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try saved.jsonData().write(to: url(of: saved.id), options: .atomic)
        return saved
    }

    /// Removes a personal theme.
    public func remove(_ id: UUID) throws {
        let file = url(of: id)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    /// Adds a theme from a JSON file, such as one exported from a reader. A
    /// theme whose ID is already in the library, or a built-in theme, comes
    /// in as a copy.
    /// - Returns: The saved theme.
    @discardableResult
    public func importTheme(at file: URL) throws -> StyleTheme {
        var theme = try StyleTheme.decode(Data(contentsOf: file))
        if theme.isBuiltin || self.theme(theme.id) != nil {
            theme = theme.customizedCopy(name: theme.name)
        }
        theme.origin = .personal
        theme.revision = 0
        return try save(theme)
    }
}
