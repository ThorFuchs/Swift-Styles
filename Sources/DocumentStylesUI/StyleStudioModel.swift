#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import ColorKit
import Foundation
import Observation
import Paint
import ResourceDelivery

/// The parts of a Style Studio window, in sidebar order.
public enum StyleStudioSection: String, CaseIterable, Identifiable, Sendable {
    case usages, styles, colors, palettes, scale, surfaces, fonts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .usages: "Uses"
        case .styles: "Styles"
        case .colors: "Colors"
        case .palettes: "Palettes"
        case .scale: "Scale"
        case .surfaces: "Surfaces"
        case .fonts: "Fonts"
        }
    }

    public var systemImage: String {
        switch self {
        case .usages: "doc.on.doc"
        case .styles: "textformat.alt"
        case .colors: "paintpalette"
        case .palettes: "swatchpalette"
        case .scale: "ruler"
        case .surfaces: "square.grid.3x3"
        case .fonts: "textformat"
        }
    }
}

/// The faces this app session has added, shared by every Style Studio and Font Studio window.
///
/// Pickers show the union of these and the document's own faces (`FontSelection`). Nothing here
/// is written into a project until a window binds a face and applies.
@MainActor @Observable
public final class FontSessionModel {
    public private(set) var faces: [FontStudioFace] = []
    public let studio: FontStudio?
    /// Loads single families on request, or `nil` when the host offers no loading. Pack IDs of its
    /// index are the catalog's family IDs.
    public let delivery: ResourceLoader?
    /// The faces of the catalog whose bytes were checked, and why each other runtime face isn't offered.
    public private(set) var verified: [FontStudioFace] = []
    public private(set) var unavailable: [String: FontStudio.Unavailable] = [:]
    public var refused: [String: String] { unavailable.mapValues(\.description) }
    /// Keeps the file of an import, for example in the app's font library. It runs before the face is offered; when
    /// it throws, the import is refused with the error. Without it the session holds only the face's description.
    @ObservationIgnored public var keepImport: ((FontStudioFace, Data) throws -> Void)?
    private var hostFiles: FontFileRoots?
    @ObservationIgnored private var checks = 0

    /// - Parameters:
    ///   - studio: The provider catalog, or `nil` when the host has none.
    ///   - files: The base bundle and the runtime packs the host links.
    ///   - delivery: Loads families the host doesn't link. Its installed families are offered at once.
    public init(studio: FontStudio?, files: FontFileRoots?, delivery: ResourceLoader? = nil) {
        self.studio = studio
        self.delivery = delivery
        relink(files)
    }

    /// A provider checkout with every pack it contains.
    public convenience init(studio: FontStudio?, fontRoot: URL?) {
        self.init(studio: studio, files: fontRoot.map { FontFileRoots.checkout($0) })
    }

    /// Verifies again with other linked packs, for example after the host loaded one. Faces already
    /// in the session stay; nothing from an earlier answer is kept.
    public func relink(_ files: FontFileRoots?) {
        hostFiles = files
        checks += 1
        if let studio, let files = self.files {
            show(studio.verifiedFaces(files: files))
        } else {
            show(([], [:]))
        }
    }

    /// The host's files plus the families loaded into its store.
    public var files: FontFileRoots? {
        guard let loaded = delivery?.directories, !loaded.isEmpty else { return hostFiles }
        var files = hostFiles ?? FontFileRoots(base: nil)
        files.families.merge(loaded) { host, _ in host }
        return files
    }

    private func show(_ result: (faces: [FontStudioFace], unavailable: [String: FontStudio.Unavailable])) {
        verified = result.faces
        unavailable = result.unavailable
    }

    /// Checks every file again without blocking the window. Only the latest check counts.
    private func recheck() async {
        guard let studio, let files else { return relink(hostFiles) }
        checks += 1
        let check = checks
        let result = await Task.detached { studio.verifiedFaces(files: files) }.value
        if check == checks { show(result) }
    }

    /// Loads a family because the person asked for it, then offers its faces.
    public func load(_ familyID: String) async {
        guard let delivery else { return }
        await delivery.load(familyID)
        await recheck()
    }

    /// Deletes a loaded family and withdraws its faces from the session. Documents keep their bindings.
    public func unload(_ familyID: String) async throws {
        guard let delivery else { return }
        try await delivery.remove(familyID)
        await recheck()
        faces.removeAll { face in
            face.origin == .catalog && face.familyID == familyID
                && !verified.contains { $0.sha256 == face.sha256 && $0.faceIndex == face.faceIndex }
        }
    }

    /// A family that a style binds and this host doesn't have.
    public struct MissingFamily: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var selectors: [String]
        /// The pack that holds the exact bound files, or `nil` if this host can't load them.
        public var pack: ResourcePack?
    }

    /// The bound families whose exact files are neither in the catalog's verified faces nor in the
    /// session. A family is loadable only if one pack has all of its bound files.
    public func missingFamilies(in sources: StyleProjectSources) -> [MissingFamily] {
        guard studio != nil else { return [] }
        let present = Set((verified + faces).map { "\($0.sha256.lowercased()):\($0.faceIndex)" })
        let missing = sources.fontBindings.filter { !present.contains("\($0.value.sha256.lowercased()):\($0.value.faceIndex)") }
        return Dictionary(grouping: missing, by: \.value.familyID).map { id, bindings in
            let digests = Set(bindings.map { $0.value.sha256.lowercased() })
            let pack = delivery?.index.pack(id).flatMap { pack in
                digests.isSubset(of: pack.files.map(\.sha256)) ? pack : nil
            }
            return MissingFamily(id: id, name: bindings[0].value.familyName, selectors: bindings.map(\.key).sorted(), pack: pack)
        }.sorted { $0.name < $1.name }
    }

    /// Adds a face to the session. A face with the same bytes and index is kept once.
    public func add(_ face: FontStudioFace) {
        guard !faces.contains(where: { $0.sha256 == face.sha256 && $0.faceIndex == face.faceIndex }) else { return }
        faces.append(face)
    }

    public func remove(_ face: FontStudioFace) {
        faces.removeAll { $0.sha256 == face.sha256 && $0.faceIndex == face.faceIndex }
    }

    public func contains(_ face: FontStudioFace) -> Bool {
        faces.contains { $0.sha256 == face.sha256 && $0.faceIndex == face.faceIndex }
    }
}

/// One Style Studio window: one document's draft, its preview and the apply decision.
///
/// Each window opens its own session from the library, so two windows never share edits. Saving
/// checks the base revision: a window whose project another window saved first is refused and
/// keeps its draft.
@MainActor @Observable
public final class StyleStudioModel {
    /// The library of the window's project, or `nil` when the window edits a style file.
    public let library: StyleLibrary?
    /// The library of the window's style file.
    public let styles: StyleDocumentLibrary?
    public let document: String
    public private(set) var session: StyleStudioSession
    public private(set) var preview: StyleStudioPreview
    public private(set) var tokens: StudioTokens
    /// The roles and styles of the draft, or `nil` when the style document cannot be read.
    public private(set) var roles: RoleStudio?
    /// The palettes and color backgrounds of the draft.
    public private(set) var palettes: PaletteStudio
    public var section: StyleStudioSection = .colors
    public var previewMode: ThemeMode = .light
    /// The last refused edit or apply, shown until the next change.
    public private(set) var message: String?
    public private(set) var lastResult: StyleStudioResult?
    public let surface: SurfaceStudio?

    public convenience init(library: StyleLibrary, document: String) throws {
        try self.init(library: library, styles: nil, document: document, session: library.session(for: document))
    }

    /// A window for one style of a folder of style files.
    public convenience init(styles: StyleDocumentLibrary, style id: UUID) throws {
        let session = try Self.session(for: id, in: styles)
        try self.init(library: nil, styles: styles, document: session.document, session: session)
    }

    private static func session(for id: UUID, in styles: StyleDocumentLibrary) throws -> StyleStudioSession {
        guard let style = try styles.style(id) else { throw StyleLibrary.Failure.unknownDocument(id.uuidString.lowercased()) }
        return StyleStudioSession(style: style)
    }

    private init(library: StyleLibrary?, styles: StyleDocumentLibrary?, document: String, session: StyleStudioSession) throws {
        self.library = library
        self.styles = styles
        self.document = document
        self.session = session
        preview = session.preview()
        tokens = session.draft.studioTokens
        roles = try? session.draft.roleStudio()
        palettes = session.draft.paletteStudio
        surface = try? SurfaceStudio()
    }

    public var hasChanges: Bool { session.hasChanges }
    public var canUndo: Bool { session.draft.canUndo }
    public var canRedo: Bool { session.draft.canRedo }
    public var canApply: Bool { session.hasChanges && preview.canApply }
    public var otherUsages: [String] { session.otherUsages }
    public var sources: StyleProjectSources { session.draft.sources }

    /// The paint bindings of the resources document.
    public var paintBindings: [String] { (sources.resources["paints"]?.objectValue ?? [:]).keys.sorted() }

    /// The font selectors of the resources document, those that name only a family included.
    public var fontSelectors: [String] { sources.fontSelectors }

    /// Runs one edit on the draft. A refused edit leaves the draft as it was and says why.
    public func edit(_ change: (inout StyleProjectDraft) throws -> Void) {
        var draft = session.draft
        do {
            try change(&draft)
            session.draft = draft
            message = nil
            refresh()
        } catch {
            message = Self.describe(error)
        }
    }

    public func undo() {
        edit { try $0.undo() }
    }

    public func redo() {
        edit { try $0.redo() }
    }

    /// Drops every edit of this window.
    public func cancel() {
        session.cancel()
        message = nil
        refresh()
    }

    /// Writes the draft for this document only, or for every document that uses the project.
    /// On success the window reopens the session at the new revision.
    @discardableResult
    public func apply(_ scope: StyleStudioScope) -> Bool {
        do {
            if let library {
                lastResult = try library.apply(session, scope: scope)
            } else if let styles {
                let style = try styles.apply(session)
                lastResult = StyleStudioResult(project: style.name, revision: style.revision, documents: [document])
            }
            session = try stored()
            message = nil
            refresh()
            return true
        } catch {
            message = Self.describe(error)
            return false
        }
    }

    /// Reopens the session from the library, dropping this window's draft.
    public func reload() throws {
        session = try stored()
        message = nil
        refresh()
    }

    /// A new session on what the library holds now.
    private func stored() throws -> StyleStudioSession {
        if let library { return try library.session(for: document) }
        guard let styles, let id = UUID(uuidString: document) else { throw StyleLibrary.Failure.unknownDocument(document) }
        return try Self.session(for: id, in: styles)
    }

    private func refresh() {
        preview = session.preview()
        tokens = session.draft.studioTokens
        roles = try? session.draft.roleStudio()
        palettes = session.draft.paletteStudio
    }

    /// The page color in both modes, or white and black while the draft doesn't compile.
    var page: StudioSwatch {
        let resolved = preview.compiled?.resolved
        return StudioSwatch(light: resolved?.light.paper.hex ?? "#FFFFFF", dark: resolved?.dark.paper.hex ?? "#000000")
    }

    /// The resolved hex of a color token in a mode, following aliases.
    public func hex(_ path: TokenPath, _ mode: ThemeMode) -> String? {
        if let color = preview.compiled?.tokens[mode]?.color(path) { return StudioColor.hex([color.red, color.green, color.blue]) }
        return tokens[path]?.slots[mode].flatMap { StudioColor.hex(of: $0.value) }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case StyleLibrary.Failure.invalid(let diagnostics):
            "Not applied: " + diagnostics.filter { $0.severity == .error }.map(\.description).joined(separator: "; ")
        case let error as StudioEditError:
            switch error {
            case .alias(let target): "This value refers to \(target). Edit \(target) instead."
            case .invalidHex(let text): "“\(text)” is not a #RRGGBB color."
            case .invalidValue(let text): "“\(text)” is not a valid size."
            case .notAColor(let path): "\(path) is not a color."
            case .notADimension(let path): "\(path) is not a size."
            case .invalidName: "A name has 1 to 60 characters."
            case .paletteSize: "A palette has 2 to 16 colors."
            case .tooMany(let kind, let limit): "A style holds \(limit) \(kind) at most."
            case .inUse(let name, let styles): "“\(name)” is still used by \(styles.joined(separator: ", ")). Choose another one there first."
            case .notFound(let name): "There is no “\(name)”."
            case .noDarkMode: "This style has no dark mode, so both values must be the same."
            }
        case let error as StyleAssignmentError:
            switch error {
            case .roleReserved: "The page has no style. Choose its color instead."
            case .styleNotFound(let name): "There is no style “\(name)”."
            case .styleExists(let name): "There is already a style “\(name)”."
            case .invalidStyleName: "A style needs a name without spaces at its ends."
            case .styleCycle(let name): "“\(name)” can’t inherit from a style that inherits from it."
            case .styleInUse(let name): "“\(name)” is still in use."
            case .propertyNotAllowed(let property, let role): "\(role) does not accept \(property)."
            case .valueNotFound(let property, let value): "“\(value)” can’t be used for \(property)."
            }
        case StyleProjectError.revisionConflict(let expected, let found):
            "Another window saved this style first (revision \(found), this window started at \(expected)). "
                + "Your edits are kept; reload to start from the saved style."
        case StyleDocumentError.revisionConflict(let expected, let found):
            "This style was saved in another place first (revision \(found), this window started at \(expected)). "
                + "Your edits are kept; reload to start from the saved style."
        case let error as StyleDocumentError:
            error.localizedDescription
        case StyleProjectError.nothingToUndo:
            "Nothing to undo."
        case StyleProjectError.nothingToRedo:
            "Nothing to redo."
        default:
            "\(error)"
        }
    }
}
#endif
