// SPDX-License-Identifier: Apache-2.0
// One style in one file: the tokens, resources and styles of a style project, the page styles that
// belong to it, and an identity that stays when the file is renamed, edited or passed on. The theme
// is computed from it. Fields that this version doesn't know survive opening and saving.
import DesignTokensCore
import DocumentStyles
import Foundation

public enum StyleDocumentError: Error, Equatable, Sendable, LocalizedError {
    /// Not a style file, or a damaged one.
    case unreadable(String)
    /// Written by a later release. The value is the format.
    case newerFormat(String)
    case tooLarge
    case invalidIdentity
    /// The ID of a page style that appears twice, or of a default page style that isn't there.
    case invalidPageStyle(UUID)
    /// The errors of a style that doesn't compile.
    case invalid([StyleDiagnostic])
    /// Someone else saved the style first.
    case revisionConflict(expected: Int, found: Int)

    public var errorDescription: String? {
        switch self {
        case .unreadable: "The file isn’t a style."
        case .newerFormat: "The style was saved by a newer version. Update the app to open it."
        case .tooLarge: "The file is too large for a style."
        case .invalidIdentity: "The style’s name, summary or category is empty or too long."
        case .invalidPageStyle: "The style’s page styles don’t fit together."
        case .invalid(let diagnostics): "The style has errors: \(diagnostics.map(\.detail).joined(separator: "; "))."
        case .revisionConflict: "The style was changed in another place since you opened it."
        }
    }
}

/// A complete style as one JSON file, such as `Petrol.styledoc`.
///
/// ```swift
/// let style = try StyleDocument.open(Data(contentsOf: url))   // also themes and project files
/// let compiled = try style.compile()
/// let css = CSSThemeProjector.stylesheet(for: compiled.resolved, mode: .light)
/// ```
public struct StyleDocument: Equatable, Sendable, Identifiable {
    public static let format = "swift-styles.styledoc/1"
    public static let fileExtension = "styledoc"
    /// A style is a few hundred kilobytes at most. Fonts and images are not part of it.
    public static let maximumBytes = 4_194_304
    public static let maximumPageStyles = 24
    /// How many earlier versions a style remembers.
    public static let maximumHistory = 32

    /// Stays the same for every revision of the style, in every app.
    public var id: UUID
    /// 0 until first saved, then counting up with each save.
    public var revision: Int
    public var name: String
    public var summary: String
    public var category: String
    /// The style this one was copied from.
    public var basedOn: ThemeBasedOn?
    public var sources: StyleProjectSources
    public var pageStyles: [PageStyle]
    /// The ID of the page style that documents start with.
    public var defaultPageStyle: UUID?
    /// The ``contentDigest()`` of the last saved versions before this one, oldest first. It tells a later
    /// version of a style from a copy that was changed separately, which the revision alone can't.
    /// ``nextRevision(after:)`` keeps it.
    public internal(set) var history: [String] = []
    /// Fields of the file that this version doesn't know.
    var others: [String: JSONValue] = [:]

    public init(
        id: UUID = UUID(), revision: Int = 0, name: String, summary: String = "", category: String = "",
        basedOn: ThemeBasedOn? = nil, sources: StyleProjectSources, pageStyles: [PageStyle] = [], defaultPageStyle: UUID? = nil
    ) {
        self.id = id
        self.revision = revision
        self.name = name
        self.summary = summary
        self.category = category
        self.basedOn = basedOn
        self.sources = sources
        self.pageStyles = pageStyles
        self.defaultPageStyle = defaultPageStyle
    }

    /// The style of a theme. A personal theme keeps its ID and revision. A built-in theme, which is never
    /// edited, gives a new style based on it.
    public init(theme: StyleTheme) throws {
        let sources = try StyleProjectSources(theme: theme)
        self.init(
            id: theme.isBuiltin ? UUID() : theme.id, revision: theme.isBuiltin ? 0 : theme.revision, name: theme.name,
            summary: theme.summary, category: theme.category,
            basedOn: theme.isBuiltin ? ThemeBasedOn(id: theme.id, revision: theme.revision) : theme.basedOn, sources: sources)
    }

    /// The page style that documents start with, if the style has one.
    public var pageStyle: PageStyle? {
        pageStyles.first { $0.id == defaultPageStyle }
    }

    /// Compiles the style. The theme has the style's ID, revision and name.
    public func compile(overrides: DocumentStyleOverrides = .init()) throws -> CompiledStyleProject {
        try namedSources().compile(
            overrides: overrides, revision: revision,
            identity: StyleThemeIdentity(id: id, name: name, summary: summary, category: category, basedOn: basedOn))
    }

    /// The theme of the style, for apps that work with themes.
    public func theme() throws -> StyleTheme { try compile().theme }

    /// The sources with the style's name, which the parts of the project repeat.
    func namedSources() throws -> StyleProjectSources {
        var result = sources
        try result.styles.set(["name"], to: .string(name))
        return result
    }

    /// The style with a trimmed name, or why it isn't valid.
    public func validated() throws -> StyleDocument { try checked().style }

    /// The valid style and what it compiles to.
    func checked() throws -> (style: StyleDocument, compiled: CompiledStyleProject) {
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(result.name.count), summary.count <= 600, category.count <= 60, revision >= 0,
              basedOn?.id != id, pageStyles.count <= Self.maximumPageStyles else { throw StyleDocumentError.invalidIdentity }
        var seen = Set<UUID>()
        for style in pageStyles where !seen.insert(style.id).inserted { throw StyleDocumentError.invalidPageStyle(style.id) }
        if let id = defaultPageStyle, !seen.contains(id) { throw StyleDocumentError.invalidPageStyle(id) }
        result.pageStyles = try pageStyles.map { try $0.validated() }
        result.sources = try result.namedSources()
        do {
            return (result, try result.compile())
        } catch StyleCompileError.failed(let diagnostics) {
            throw StyleDocumentError.invalid(diagnostics.filter { $0.severity == .error })
        } catch StyleCompileError.invalidFormat(let format) {
            throw StyleDocumentError.newerFormat(format)
        }
    }

    /// A copy with a new ID that remembers where it came from, for changes that shouldn't reach other documents.
    public func customizedCopy(name: String? = nil) -> StyleDocument {
        var result = self
        result.id = UUID()
        result.revision = 0
        result.history = []
        result.name = name ?? "\(self.name) Copy"
        result.basedOn = ThemeBasedOn(id: id, revision: revision)
        return result
    }

    /// This style as the next saved version after `previous`, for apps that write style files themselves.
    /// ``StyleDocumentLibrary/save(_:)`` does the same.
    /// - Parameter previous: The version that the changes started from, as it was last saved.
    public func nextRevision(after previous: StyleDocument) throws -> StyleDocument {
        guard previous.id == id else { throw StyleDocumentError.invalidIdentity }
        var result = self
        result.revision = previous.revision + 1
        let digest = try previous.contentDigest()
        result.history = Array((previous.history.filter { $0 != digest } + [digest]).suffix(Self.maximumHistory))
        return result
    }

    /// Adds a page style or replaces the one with its ID.
    public mutating func setPageStyle(_ style: PageStyle, isDefault: Bool = false) {
        if let index = pageStyles.firstIndex(where: { $0.id == style.id }) {
            pageStyles[index] = style
        } else {
            pageStyles.append(style)
        }
        if isDefault { defaultPageStyle = style.id }
    }

    public mutating func removePageStyle(_ id: UUID) {
        pageStyles.removeAll { $0.id == id }
        if defaultPageStyle == id { defaultPageStyle = nil }
    }

    /// A file name for the style, such as `Petrol.styledoc`.
    public var suggestedFileName: String { StyleFileName.base(name) + "." + Self.fileExtension }

    // MARK: File

    private static let fields: Set<String> = [
        "format", "id", "revision", "name", "summary", "category", "basedOn", "tokens", "resources", "styles", "pageStyles",
        "pageStyle", "history",
    ]

    private func json() throws -> JSONValue {
        let encoder = JSONEncoder()
        var root = others
        let sources = try namedSources()
        root["format"] = .string(Self.format)
        root["id"] = .string(id.uuidString.lowercased())
        root["revision"] = .number(Double(revision))
        root["name"] = .string(name)
        root["summary"] = summary.isEmpty ? nil : .string(summary)
        root["category"] = category.isEmpty ? nil : .string(category)
        root["basedOn"] = try basedOn.map { try JSONValue(data: encoder.encode($0)) }
        root["tokens"] = sources.resolver
        root["resources"] = sources.resources
        root["styles"] = sources.styles
        root["pageStyles"] = pageStyles.isEmpty ? nil : .array(try pageStyles.map { try JSONValue(data: $0.jsonData()) })
        root["history"] = history.isEmpty ? nil : .array(history.map { .string($0) })
        root["pageStyle"] = defaultPageStyle.map { .string($0.uuidString.lowercased()) }
        return .object(root)
    }

    /// The bytes of the file. The same style always gives the same bytes.
    public func data() throws -> Data { try StyleProjectSources.encoded(json()) }

    /// SHA-256 of what the style says, without its revision and history. Two styles with the same ID and digest are the same.
    public func contentDigest() throws -> String {
        var copy = self
        copy.revision = 0
        copy.history = []
        return ResourceDigest.sha256(try copy.data())
    }

    private static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Reads and checks a style file.
    public static func decode(_ data: Data) throws -> StyleDocument {
        guard data.count <= maximumBytes else { throw StyleDocumentError.tooLarge }
        guard let root = try? JSONValue(data: data), case .object(let members) = root else {
            throw StyleDocumentError.unreadable("no JSON object")
        }
        return try decode(members)
    }

    private static func decode(_ members: [String: JSONValue]) throws -> StyleDocument {
        guard let format = members["format"]?.stringValue else { throw StyleDocumentError.unreadable("format") }
        guard format == Self.format else {
            throw format.hasPrefix("swift-styles.styledoc/")
                ? StyleDocumentError.newerFormat(format) : StyleDocumentError.unreadable(format)
        }
        func text(_ key: String) throws -> String {
            guard let value = members[key] else { return "" }
            guard let text = value.stringValue else { throw StyleDocumentError.unreadable(key) }
            return text
        }
        func identifier(_ key: String) throws -> UUID? {
            guard let value = members[key] else { return nil }
            guard let id = value.stringValue.flatMap(UUID.init(uuidString:)) else { throw StyleDocumentError.unreadable(key) }
            return id
        }
        guard let id = try identifier("id") else { throw StyleDocumentError.unreadable("id") }
        guard let revision = members["revision"]?.numberValue.flatMap({ Int(exactly: $0) }) else {
            throw StyleDocumentError.unreadable("revision")
        }
        guard let tokens = members["tokens"], let resources = members["resources"], let styles = members["styles"] else {
            throw StyleDocumentError.unreadable("tokens, resources, styles")
        }
        let encoder = JSONEncoder()
        var pages: [PageStyle] = []
        if let value = members["pageStyles"] {
            guard let list = value.arrayValue, list.count <= maximumPageStyles else { throw StyleDocumentError.unreadable("pageStyles") }
            for page in list {
                if let version = page["formatVersion"]?.numberValue, version > Double(PageStyle.currentFormatVersion) {
                    throw StyleDocumentError.newerFormat("page style \(version)")
                }
                guard let style = try? PageStyle.decode(encoder.encode(page)) else { throw StyleDocumentError.unreadable("pageStyles") }
                pages.append(style)
            }
        }
        var basedOn: ThemeBasedOn?
        if let value = members["basedOn"] {
            guard let origin = try? JSONDecoder().decode(ThemeBasedOn.self, from: encoder.encode(value)) else {
                throw StyleDocumentError.unreadable("basedOn")
            }
            basedOn = origin
        }
        var result = StyleDocument(
            id: id, revision: revision, name: try text("name"), summary: try text("summary"), category: try text("category"),
            basedOn: basedOn, sources: StyleProjectSources(resolver: tokens, resources: resources, styles: styles),
            pageStyles: pages, defaultPageStyle: try identifier("pageStyle"))
        if let value = members["history"] {
            guard let digests = value.arrayValue?.map(\.stringValue), digests.allSatisfy({ $0.map(isDigest) ?? false }) else {
                throw StyleDocumentError.unreadable("history")
            }
            result.history = Array(digests.compactMap { $0 }.suffix(maximumHistory))
        }
        result.others = members.filter { !fields.contains($0.key) }
        do {
            return try result.validated()
        } catch let error as StyleDocumentError {
            throw error
        } catch {
            throw StyleDocumentError.unreadable("\(error)")
        }
    }

    /// Opens a style file, a theme or an exported style project. The original is only read.
    ///
    /// A project file has no ID. The same file always gives the same one.
    public static func open(_ data: Data) throws -> StyleDocument {
        guard data.count <= maximumBytes else { throw StyleDocumentError.tooLarge }
        guard let root = try? JSONValue(data: data), case .object(let members) = root else {
            throw StyleDocumentError.unreadable("no JSON object")
        }
        if let version = members["formatVersion"]?.numberValue, members["format"] == nil, members["fonts"] != nil {
            guard version <= Double(StyleTheme.currentFormatVersion) else { throw StyleDocumentError.newerFormat("theme \(version)") }
            do {
                return try StyleDocument(theme: StyleTheme.decode(data)).validated()
            } catch let error as StyleDocumentError {
                throw error
            } catch {
                throw StyleDocumentError.unreadable("\(error)")
            }
        }
        guard members["format"]?.stringValue == StyleProjectFile.format else { return try decode(members) }
        guard let file = try? JSONDecoder().decode(StyleProjectFile.self, from: data), file.revision >= 0 else {
            throw StyleDocumentError.unreadable(StyleProjectFile.format)
        }
        let sources = StyleProjectSources(resolver: file.resolver, resources: file.resources, styles: file.styles)
        var hex = String(ResourceDigest.sha256(try StyleProjectSources.encoded(root)).prefix(32))
        for index in [20, 16, 12, 8] { hex.insert("-", at: hex.index(hex.startIndex, offsetBy: index)) }
        return try StyleDocument(
            id: UUID(uuidString: hex)!, revision: file.revision, name: String(file.name.prefix(100)), sources: sources).validated()
    }
}

enum StyleFileName {
    /// A name without the characters that file systems or shells give a meaning.
    static func base(_ name: String) -> String {
        let cleaned = name.map { character -> Character in
            character.isLetter || character.isNumber || " -_".contains(character) ? character : "-"
        }
        let text = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: " -"))
        return text.isEmpty ? "Style" : String(text.prefix(80))
    }
}
