#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import ColorKit
import Foundation
import Observation
import Paint

/// The parts of a Style Studio window, in sidebar order.
public enum StyleStudioSection: String, CaseIterable, Identifiable, Sendable {
    case usages, styles, colors, scale, surfaces, fonts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .usages: "Uses"
        case .styles: "Styles"
        case .colors: "Colors"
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
    /// The faces of the catalog whose bytes were checked, and why each other runtime face isn't offered.
    public private(set) var verified: [FontStudioFace] = []
    public private(set) var unavailable: [String: FontStudio.Unavailable] = [:]
    public var refused: [String: String] { unavailable.mapValues(\.description) }

    /// - Parameters:
    ///   - studio: The provider catalog, or `nil` when the host has none.
    ///   - files: The base bundle and the runtime packs the host links.
    public init(studio: FontStudio?, files: FontFileRoots?) {
        self.studio = studio
        relink(files)
    }

    /// A provider checkout with every pack it contains.
    public convenience init(studio: FontStudio?, fontRoot: URL?) {
        self.init(studio: studio, files: fontRoot.map { FontFileRoots.checkout($0) })
    }

    /// Verifies again with other linked packs, for example after the host loaded one. Faces already
    /// in the session stay; nothing from an earlier answer is kept.
    public func relink(_ files: FontFileRoots?) {
        if let studio, let files {
            let result = studio.verifiedFaces(files: files)
            verified = result.faces
            unavailable = result.unavailable
        } else {
            verified = []
            unavailable = [:]
        }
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
    public let library: StyleLibrary
    public let document: String
    public private(set) var session: StyleStudioSession
    public private(set) var preview: StyleStudioPreview
    public private(set) var tokens: StudioTokens
    /// The roles and styles of the draft, or `nil` when the style document cannot be read.
    public private(set) var roles: RoleStudio?
    public var section: StyleStudioSection = .colors
    public var previewMode: ThemeMode = .light
    /// The last refused edit or apply, shown until the next change.
    public private(set) var message: String?
    public private(set) var lastResult: StyleStudioResult?
    public let surface: SurfaceStudio?

    public init(library: StyleLibrary, document: String) throws {
        self.library = library
        self.document = document
        let session = try library.session(for: document)
        self.session = session
        preview = session.preview()
        tokens = session.draft.studioTokens
        roles = try? session.draft.roleStudio()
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

    /// The font selectors of the resources document.
    public var fontSelectors: [String] { sources.fontBindings.keys.sorted() }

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
            let result = try library.apply(session, scope: scope)
            lastResult = result
            session = try library.session(for: document)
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
        session = try library.session(for: document)
        message = nil
        refresh()
    }

    private func refresh() {
        preview = session.preview()
        tokens = session.draft.studioTokens
        roles = try? session.draft.roleStudio()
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
