import Foundation

/// One page style being edited, with its undo steps.
///
/// A draft may be invalid for a while, such as during typing. Then
/// ``problem`` names the reason and it can't be saved.
public struct PageStyleDraft: Equatable, Sendable {
    public private(set) var style: PageStyle
    /// The saved style the draft started from, `nil` for a new one.
    public private(set) var saved: PageStyle?
    private var undoSteps: [PageStyle] = []
    private var redoSteps: [PageStyle] = []
    private var lastField: String?

    public init(_ style: PageStyle, saved: PageStyle?) {
        self.style = style
        self.saved = saved
    }

    public var hasChanges: Bool { style != saved }
    public var canUndo: Bool { !undoSteps.isEmpty }
    public var canRedo: Bool { !redoSteps.isEmpty }

    /// Why the draft can't be saved.
    public var problem: PageStyleError? {
        do {
            _ = try style.validated()
            return nil
        } catch { return error as? PageStyleError }
    }

    /// Changes the style as one undo step.
    /// - Parameter field: Edits of the same field that follow one another,
    ///   such as typed letters, are one step.
    public mutating func edit(_ field: String? = nil, _ change: (inout PageStyle) -> Void) {
        var next = style
        change(&next)
        guard next != style else { return }
        if field == nil || field != lastField { undoSteps.append(style) }
        lastField = field
        redoSteps = []
        style = next
    }

    public mutating func undo() {
        guard let step = undoSteps.popLast() else { return }
        redoSteps.append(style)
        style = step
        lastField = nil
    }

    public mutating func redo() {
        guard let step = redoSteps.popLast() else { return }
        undoSteps.append(style)
        style = step
        lastField = nil
    }
}

/// The state of a page studio window: the styles of a library and a draft
/// for each one the window edits. Nothing is written until ``save()``.
public struct PageStudio: Sendable {
    public let library: PageStyleLibrary
    /// The styles as last read from the library.
    public private(set) var stored: [PageStyle]
    /// The files in the library that aren't valid page styles.
    public private(set) var unreadableFiles: [String]
    private var drafts: [UUID: PageStyleDraft] = [:]
    /// New styles that were never saved, in the order they were made.
    private var newStyles: [UUID] = []
    public private(set) var selection: UUID

    /// - Parameter selection: The style to show first. If the library doesn't
    ///   have it, the first built-in one is shown.
    public init(library: PageStyleLibrary, selection: UUID? = nil) {
        self.library = library
        stored = library.allStyles()
        unreadableFiles = library.unreadableFiles()
        let first = BuiltinPageStyles.all[0].id
        self.selection = stored.contains { $0.id == selection } ? selection ?? first : first
    }

    /// Every style as the window shows it: built-in, personal, then new.
    public var styles: [PageStyle] {
        stored.map { drafts[$0.id]?.style ?? $0 } + newStyles.compactMap { drafts[$0]?.style }
    }

    /// The selected style as a draft. Built-in ones can't be changed.
    public var draft: PageStyleDraft {
        if let draft = drafts[selection] { return draft }
        let style = stored.first { $0.id == selection } ?? BuiltinPageStyles.all[0]
        return PageStyleDraft(style, saved: style)
    }

    public var style: PageStyle { draft.style }
    public var isEditable: Bool { style.origin == .personal }
    public var canSave: Bool { isEditable && draft.hasChanges && draft.problem == nil }

    public func hasChanges(_ id: UUID) -> Bool { drafts[id]?.hasChanges ?? false }
    /// Whether closing the window would lose edits.
    public var hasUnsavedChanges: Bool { drafts.values.contains(where: \.hasChanges) }

    /// Shows another style. The draft of the previous one is kept.
    public mutating func select(_ id: UUID) {
        guard styles.contains(where: { $0.id == id }) else { return }
        selection = id
    }

    public mutating func edit(_ field: String? = nil, _ change: (inout PageStyle) -> Void) {
        guard isEditable else { return }
        var draft = draft
        let (id, revision) = (draft.style.id, draft.style.revision)
        draft.edit(field) {
            change(&$0)
            $0.id = id
            $0.revision = revision
            $0.origin = .personal
        }
        drafts[selection] = draft
    }

    public mutating func undo() {
        drafts[selection]?.undo()
    }

    public mutating func redo() {
        drafts[selection]?.redo()
    }

    /// Makes a new personal style from the selected one and shows it. It
    /// isn't in the library until it is saved.
    public mutating func duplicate() {
        let copy = style.customizedCopy(name: freeName(style.name))
        drafts[copy.id] = PageStyleDraft(copy, saved: nil)
        newStyles.append(copy.id)
        selection = copy.id
    }

    /// Documents may name a style, so a copy gets a name of its own.
    private func freeName(_ name: String) -> String {
        let taken = Set(styles.map { $0.name.lowercased() })
        let base = String(name.prefix(90))
        return (1...).lazy.map { $0 == 1 ? "\(base) Copy" : "\(base) Copy \($0)" }
            .first { !taken.contains($0.lowercased()) }!
    }

    /// Writes the selected draft to the library. After a refusal the draft
    /// and the file are as before.
    public mutating func save() throws {
        guard isEditable else { throw PageStyleLibraryError.builtin }
        guard draft.hasChanges else { return }
        let saved = try library.save(draft.style)
        drafts[saved.id] = nil
        newStyles.removeAll { $0 == saved.id }
        reload()
    }

    /// Drops the edits of the selected style and reads it again. A style that
    /// was never saved disappears.
    public mutating func revert() {
        drafts[selection] = nil
        newStyles.removeAll { $0 == selection }
        reload()
    }

    /// Removes the selected personal style from the library.
    public mutating func remove() throws {
        guard isEditable else { throw PageStyleLibraryError.builtin }
        if !newStyles.contains(selection) { try library.remove(selection) }
        revert()
    }

    /// Adds a page style from a JSON file and shows it.
    public mutating func importStyle(at file: URL) throws {
        let style = try library.importStyle(at: file)
        reload()
        selection = style.id
    }

    /// Reads the library again. Drafts stay, also of a style that another
    /// window removed; saving brings it back.
    public mutating func reload() {
        stored = library.allStyles()
        unreadableFiles = library.unreadableFiles()
        let known = Set(stored.map(\.id))
        newStyles.removeAll(where: known.contains)
        for id in drafts.keys.sorted(by: { $0.uuidString < $1.uuidString })
        where !known.contains(id) && !newStyles.contains(id) { newStyles.append(id) }
        if !known.contains(selection), !newStyles.contains(selection) { selection = BuiltinPageStyles.all[0].id }
    }
}
