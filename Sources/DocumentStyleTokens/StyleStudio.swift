// SPDX-License-Identifier: Apache-2.0
// Style Studio's model: a library of style projects and the documents that use them, and one
// editing session per window. A session edits a draft, previews both modes and applies either to
// this document only or to every use. Windows, document access, permissions and the undo manager
// belong to the host; everything here reads and writes local files only.
import DesignTokensCore
import DocumentStyles
import Foundation

/// A built-in style project. Editing one always starts a personal copy; the template stays as shipped.
public struct StyleTemplate: Equatable, Sendable {
    public var name: String
    public var sources: StyleProjectSources

    public init(name: String, sources: StyleProjectSources) {
        self.name = name
        self.sources = sources
    }

    /// SHA-256 over the three encoded source documents, recorded with every copy.
    public var digest: String {
        let data = [sources.resolver, sources.resources, sources.styles].compactMap { try? StyleProjectSources.encoded($0) }
        return ResourceDigest.sha256(data.reduce(Data(), +))
    }
}

/// Where a project came from, kept in the library index.
public struct StyleProjectOrigin: Codable, Equatable, Sendable {
    /// `template` for a personal copy of a built-in template, `project` for a copy made by “Only here”.
    public var kind: String
    public var name: String
    /// Template digest, or the project revision the copy was made from.
    public var source: String

    public init(kind: String, name: String, source: String) {
        self.kind = kind
        self.name = name
        self.source = source
    }
}

/// The documents that use each style project. Stored as `library.json` beside the project folders;
/// every change replaces that file in one write.
public struct StyleLibrary: Sendable {
    public static let indexFile = "library.json"

    struct Index: Codable, Equatable {
        var format = "swift-styles.library/1"
        var projects: [String: Entry] = [:]
        /// Document ID → project ID.
        var documents: [String: String] = [:]
        struct Entry: Codable, Equatable {
            var origin: StyleProjectOrigin?
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case unknownProject(String)
        case unknownDocument(String)
        case projectExists(String)
        /// The draft does not compile; nothing was written.
        case invalid([StyleDiagnostic])
        case importTooLarge
        case importUnreadable
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func create(at directory: URL) throws -> StyleLibrary {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("projects"), withIntermediateDirectories: true)
        let library = StyleLibrary(directory: directory)
        try library.write(Index())
        return library
    }

    func read() throws -> Index {
        try JSONDecoder().decode(Index.self, from: Data(contentsOf: directory.appendingPathComponent(Self.indexFile)))
    }

    func write(_ index: Index) throws {
        try JSONEncoder.sorted.encode(index).write(to: directory.appendingPathComponent(Self.indexFile), options: .atomic)
    }

    public func store(_ project: String) -> StyleProjectStore {
        StyleProjectStore(directory: directory.appendingPathComponent("projects").appendingPathComponent(project))
    }

    public var projects: [String] { (try? read().projects.keys.sorted()) ?? [] }

    public func origin(of project: String) throws -> StyleProjectOrigin? {
        guard let entry = try read().projects[project] else { throw Failure.unknownProject(project) }
        return entry.origin
    }

    public func project(for document: String) throws -> String {
        guard let project = try read().documents[document] else { throw Failure.unknownDocument(document) }
        return project
    }

    /// The documents that use a project, sorted.
    public func usages(of project: String) throws -> [String] {
        try read().documents.filter { $0.value == project }.map(\.key).sorted()
    }

    /// Adds a project from sources. It must compile.
    @discardableResult
    public func add(_ project: String, sources: StyleProjectSources, origin: StyleProjectOrigin? = nil) throws -> StyleProjectStore {
        var index = try read()
        guard index.projects[project] == nil else { throw Failure.projectExists(project) }
        try Self.validate(sources)
        let store = try StyleProjectStore.create(at: store(project).directory, sources: sources)
        index.projects[project] = Index.Entry(origin: origin)
        try write(index)
        return store
    }

    /// A personal copy of a built-in template, with the template's name and digest as origin.
    @discardableResult
    public func copy(_ template: StyleTemplate, as project: String) throws -> StyleProjectStore {
        try add(project, sources: template.sources,
                origin: StyleProjectOrigin(kind: "template", name: template.name, source: template.digest))
    }

    public func assign(_ document: String, to project: String) throws {
        var index = try read()
        guard index.projects[project] != nil else { throw Failure.unknownProject(project) }
        index.documents[document] = project
        try write(index)
    }

    /// Opens an editing session for one document's project, for one window.
    public func session(for document: String) throws -> StyleStudioSession {
        let project = try project(for: document)
        let draft = try store(project).open()
        return StyleStudioSession(document: document, project: project, usages: try usages(of: project), draft: draft)
    }

    /// Writes a session. `.allUsages` saves the shared project after the revision check, so every
    /// document that uses it changes. `.onlyHere` gives this document its own copy with the edits
    /// and leaves the shared project and its other documents alone; with no other use it saves in place.
    /// The draft is compiled first: an invalid draft writes nothing.
    @discardableResult
    public func apply(_ session: StyleStudioSession, scope: StyleStudioScope) throws -> StyleStudioResult {
        guard session.hasChanges else {
            // Nothing to write: an unchanged draft never bumps a revision or forks a copy.
            return StyleStudioResult(project: session.project, revision: session.draft.baseRevision,
                                     documents: try usages(of: session.project))
        }
        try Self.validate(session.draft.sources)
        let others = try usages(of: session.project).filter { $0 != session.document }
        if scope == .allUsages || others.isEmpty {
            let revision = try store(session.project).save(session.draft)
            return StyleStudioResult(project: session.project, revision: revision, documents: try usages(of: session.project))
        }
        let existing = Set(projects)
        var name = "\(session.project)-\(session.document)"
        var suffix = 2
        while existing.contains(name) {
            name = "\(session.project)-\(session.document)-\(suffix)"
            suffix += 1
        }
        try add(name, sources: session.draft.sources, origin: StyleProjectOrigin(
            kind: "project", name: session.project, source: String(session.draft.baseRevision)))
        try assign(session.document, to: name)
        return StyleStudioResult(project: name, revision: 0, documents: [session.document])
    }

    /// Exports a saved project as one file: the three source documents and where they came from.
    public func exportData(_ project: String) throws -> Data {
        let draft = try store(project).open()
        let file = StyleProjectFile(
            format: StyleProjectFile.format, name: project, revision: draft.baseRevision,
            resolver: draft.sources.resolver, resources: draft.sources.resources, styles: draft.sources.styles)
        return try JSONEncoder.sorted.encode(file)
    }

    /// Reads an untrusted project file into a new personal project. An import never replaces a
    /// project: a taken name gets a suffix. The file must be small, well formed and compile.
    @discardableResult
    public func importProject(_ data: Data) throws -> String {
        guard data.count <= StyleProjectFile.maximumBytes else { throw Failure.importTooLarge }
        guard let file = try? JSONDecoder().decode(StyleProjectFile.self, from: data),
              file.format == StyleProjectFile.format else { throw Failure.importUnreadable }
        let cleaned = file.name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let base = String(String(cleaned).split(separator: "-").joined(separator: "-").prefix(60))
        let existing = Set(projects)
        var name = base.isEmpty ? "imported" : base
        var suffix = 2
        while existing.contains(name) {
            name = "\(base.isEmpty ? "imported" : base)-\(suffix)"
            suffix += 1
        }
        try add(name, sources: StyleProjectSources(resolver: file.resolver, resources: file.resources, styles: file.styles),
                origin: StyleProjectOrigin(kind: "import", name: file.name, source: String(file.revision)))
        return name
    }

    static func validate(_ sources: StyleProjectSources) throws {
        do {
            _ = try sources.compile()
        } catch StyleCompileError.failed(let diagnostics) {
            throw Failure.invalid(diagnostics.filter { $0.severity == .error })
        }
    }
}

/// One style project as a single exchange file.
public struct StyleProjectFile: Codable, Equatable, Sendable {
    public static let format = "swift-styles.project-file/1"
    /// A project file is a few kilobytes; anything far larger is not one.
    public static let maximumBytes = 1_048_576
    public var format: String
    public var name: String
    public var revision: Int
    public var resolver: JSONValue
    public var resources: JSONValue
    public var styles: JSONValue
}

public enum StyleStudioScope: Equatable, Sendable {
    /// “Only here”: this document only.
    case onlyHere
    /// “For all uses”: every document that uses the project.
    case allUsages
}

public struct StyleStudioResult: Equatable, Sendable {
    public var project: String
    public var revision: Int
    /// The documents that now show the change.
    public var documents: [String]

    public init(project: String, revision: Int, documents: [String]) {
        self.project = project
        self.revision = revision
        self.documents = documents
    }
}

/// One window's draft of one document's style project.
public struct StyleStudioSession: Sendable {
    public let document: String
    public let project: String
    /// Every document that uses the project when the session was opened, this one included.
    public let usages: [String]
    /// The draft the window edits; its own undo history covers the edits.
    public var draft: StyleProjectDraft
    private let original: StyleProjectSources

    init(document: String, project: String, usages: [String], draft: StyleProjectDraft) {
        self.document = document
        self.project = project
        self.usages = usages
        self.draft = draft
        self.original = draft.sources
    }

    public var hasChanges: Bool { draft.sources != original }

    /// Other documents an “all uses” apply would change.
    public var otherUsages: [String] { usages.filter { $0 != document } }

    /// Drops every edit of the window.
    public mutating func cancel() {
        draft = StyleProjectDraft(sources: original, baseRevision: draft.baseRevision)
    }

    /// Both modes as the targets would write them, with the diagnostics. Errors block apply.
    public func preview() -> StyleStudioPreview {
        do {
            let compiled = try draft.sources.compile(revision: draft.baseRevision + 1)
            var css: [ThemeMode: String] = [:]
            var diagnostics = compiled.diagnostics
            for mode in ThemeMode.allCases {
                let output = try compiled.css(mode: mode)
                css[mode] = output.source
                diagnostics += output.diagnostics
            }
            let typst = try compiled.typst(availableFamilies: Set(compiled.boundFaces.map(\.binding.familyName)))
            diagnostics += typst.theme.diagnostics + typst.style.diagnostics
            return StyleStudioPreview(
                compiled: compiled, css: css, typst: typst.style.source,
                diagnostics: Array(Set(diagnostics)).sorted { $0.description < $1.description })
        } catch StyleCompileError.failed(let diagnostics) {
            return StyleStudioPreview(compiled: nil, css: [:], typst: nil, diagnostics: diagnostics)
        } catch {
            return StyleStudioPreview(compiled: nil, css: [:], typst: nil,
                                      diagnostics: [StyleDiagnostic(.error, "preview-failed", subject: project, "\(error)")])
        }
    }
}

public struct StyleStudioPreview: Sendable {
    public var compiled: CompiledStyleProject?
    public var css: [ThemeMode: String]
    public var typst: String?
    public var diagnostics: [StyleDiagnostic]
    public var errors: [StyleDiagnostic] { diagnostics.filter { $0.severity == .error } }
    public var canApply: Bool { compiled != nil && errors.isEmpty }
}
