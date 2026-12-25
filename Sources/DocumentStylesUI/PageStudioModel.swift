#if canImport(SwiftUI)
import DocumentStyles
import Foundation
import Observation
import SwiftUI

/// The parts of a page style, in the order of the inspector.
public enum PageStudioSection: String, CaseIterable, Identifiable, Sendable {
    case page, header, footer, chapters, cover

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .page: "Page"
        case .header: "Header"
        case .footer: "Footer"
        case .chapters: "Chapters"
        case .cover: "Cover"
        }
    }
}

/// One Page Studio window: the page styles of a library and the drafts of this window.
///
/// Edits stay in the window until Save. Saving checks the revision: a style another window saved
/// first is refused and the draft is kept.
@MainActor @Observable
public final class PageStudioModel {
    public private(set) var studio: PageStudio
    /// The theme the preview shows the pages in.
    public var theme: StyleTheme { didSet { refresh() } }
    /// What the headers and footers of the preview say about the document.
    public var info: PageDocumentInfo { didSet { refresh() } }
    public var mode: ThemeMode = .light
    public var section: PageStudioSection = .page
    /// The last refused action, shown until the next change.
    public private(set) var message: String?
    /// The sample pages. While the draft isn't valid, the last valid ones stay.
    public private(set) var spreads: [[PageSketch?]] = []
    /// Headers, footers and cover text that are hard to read in the theme.
    public private(set) var warnings: [String] = []
    private(set) var resolved: ResolvedTheme?
    @ObservationIgnored private var typedField: String?

    /// - Parameters:
    ///   - selection: The page style to show first, such as the one of the open document.
    ///   - theme: The theme of the document, or the first built-in one.
    public init(
        library: PageStyleLibrary, selection: UUID? = nil, theme: StyleTheme = BuiltinThemes.all[0],
        info: PageDocumentInfo = .init(title: "Document Title", author: "Author", date: "Date")
    ) {
        studio = PageStudio(library: library, selection: selection)
        self.theme = theme
        self.info = info
        refresh()
    }

    public var style: PageStyle { studio.style }
    public var isEditable: Bool { studio.isEditable }
    /// Whether closing the window would lose edits.
    public var hasUnsavedChanges: Bool { studio.hasUnsavedChanges }

    /// Why the draft can't be saved, in words.
    public var problem: String? { studio.draft.problem.map(Self.describe) }

    /// The page style, where setting it is an edit.
    private var edited: PageStyle {
        get { style }
        set { edit { $0 = newValue } }
    }

    /// The page style as a binding. It goes through a key path, because Swift 6.3.3 crashes on a
    /// main actor closure that takes a value as large as a page style.
    func binding() -> Binding<PageStyle> { Bindable(self).edited }

    /// Makes the edits of `change`, which go through a nested binding, part of the undo step of a
    /// text field.
    func typing(_ field: String, _ change: () -> Void) {
        typedField = field
        change()
        typedField = nil
    }

    public func edit(_ field: String? = nil, _ change: (inout PageStyle) -> Void) {
        let field = field ?? typedField
        perform { $0.edit(field, change) }
    }

    public func select(_ id: UUID) { perform { $0.select(id) } }
    public func undo() { perform { $0.undo() } }
    public func redo() { perform { $0.redo() } }
    public func duplicate() { perform { $0.duplicate() } }
    public func revert() { perform { $0.revert() } }
    public func reload() { perform { $0.reload() } }

    @discardableResult
    public func save() -> Bool { perform { try $0.save() } }

    @discardableResult
    public func remove() -> Bool { perform { try $0.remove() } }

    @discardableResult
    public func importStyle(at file: URL) -> Bool {
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        return perform { try $0.importStyle(at: file) }
    }

    func show(_ error: any Error) { message = Self.describe(error) }

    @discardableResult
    private func perform(_ action: (inout PageStudio) throws -> Void) -> Bool {
        var next = studio
        do {
            try action(&next)
            studio = next
            message = nil
            refresh()
            return true
        } catch {
            show(error)
            return false
        }
    }

    private func refresh() {
        let current = try? ResolvedTheme(theme)
        resolved = current
        let pages = PageSketch.sample(of: style, info: info)
        guard !pages.isEmpty else { return }
        spreads = PageSketch.spreads(pages, in: style)
        warnings = current.flatMap { try? TypstPageProjector.module(for: style, theme: $0) }?.diagnostics
            .filter { $0.issue == .lowContrast }.map(\.detail) ?? []
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case PageStyleLibraryError.builtin:
            return "Built-in page styles can’t be changed. Duplicate this one to edit it."
        case PageStyleLibraryError.revisionConflict(let expected, let found):
            return "Another window saved this page style first (revision \(found), this window started at \(expected)). "
                + "Your edits are kept; revert to start from the saved style."
        case PageStyleLibraryError.unreadableFile(let name):
            return "\(name) can’t be read, so it wasn’t replaced. A later version may have written it."
        case PageStyleError.unsupportedFormat(let version):
            return "This page style needs a later version (format \(version))."
        case PageStyleError.invalidIdentity:
            return "A page style needs a name of at most 100 characters."
        case PageStyleError.noRoomForText:
            return "The margins and columns leave too little room for text."
        case PageStyleError.invalidValue(let part):
            return describe(part: part)
        case is DecodingError:
            return "This file isn’t a page style."
        default:
            return error.localizedDescription
        }
    }

    private static func describe(part: String) -> String {
        switch part {
        case "headerGap": "The distance to the header must fit in the top margin."
        case "footerGap": "The distance to the footer must fit in the bottom margin."
        case "paper.width", "paper.height": "The paper must measure between 1 inch and 3400 points on each side."
        case "numbering.start": "Roman numbers start at 1 or higher, all others at 0 or higher."
        case "bleed": "The bleed must be between 0 and 1 inch."
        case "landscape.gap": "The margins of landscape pages must have room for the header and the footer."
        case "index.gap": "The margins of index pages must have room for the header and the footer."
        case let part where part.hasSuffix("columns.count"): "A page has 1 to 6 columns."
        case let part where part.hasSuffix(".text"): "Fixed words need 1 to 200 characters on one line."
        case let part where part.hasSuffix(".angle"): "The angle must be between −360° and 360°."
        case let part where part.contains("margins"): "Margins can’t be negative."
        default: "This value isn’t valid: \(part)."
        }
    }
}
#endif
