// SPDX-License-Identifier: Apache-2.0
// One style in one file: older files open without loss, nothing unknown is dropped, and a library never
// overwrites a style that somebody else saved.
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing

private func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("styledoc-\(UUID().uuidString)")
}

private func petrol() throws -> StyleDocument {
    StyleDocument(name: "Petrol", sources: try Petrol.sources(), pageStyles: [BuiltinPageStyles.a4Report],
                  defaultPageStyle: BuiltinPageStyles.a4Report.id)
}

/// A theme that sets every property of every role that takes it.
private func fullTheme() throws -> StyleTheme {
    let base = BuiltinThemes.all[0]
    var theme = StyleTheme(
        formatVersion: StyleTheme.currentFormatVersion, name: "Everything", summary: "Summary", category: "Test",
        fonts: [
            ThemeFont(id: "font/body", label: "Text", family: "Literata", fallback: .serif),
            ThemeFont(id: "font/alt.x", label: "Other", family: "Hiragino 明朝 & Co. (Pro)", fallback: .sansSerif),
            ThemeFont(id: "font/alt/x", label: "Unused", family: "Iosevka", fallback: .monospace),
        ],
        colors: [
            ThemeColor(id: "color/ink", label: "Ink", light: "#101112", dark: "#F0F1F2"),
            ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#0A0B0C"),
            ThemeColor(id: "color/accent", label: "Accent", light: "#123456", dark: "#ABCDEF"),
            ThemeColor(id: "color/rule", label: "Rule", alias: "color/accent"),
        ],
        surfaces: [
            ThemeSurface(id: "surface/code", label: "Code", light: "#EEEEEE", dark: "#111111"),
            ThemeSurface(id: "surface/fade", label: "Fade", light: "#EEEEEE", lightSecondary: "#DDDDDD", dark: "#111111",
                         darkSecondary: "#222222"),
        ],
        scales: [
            ThemeScale(id: "scale/body", label: "Text", kind: .typeSize, value: 17, unit: .px),
            ThemeScale(id: "scale/big", label: "Big", kind: .typeSize, value: 1.7, unit: .rem),
            ThemeScale(id: "scale/none", label: "Taken name", kind: .spacing, value: 0.3, unit: .rem),
            ThemeScale(id: "scale/spacing-3", label: "Gap", kind: .spacing, value: 11),
            ThemeScale(id: "scale/leading", label: "Leading", kind: .leading, value: 1.47),
            ThemeScale(id: "scale/measure", label: "Measure", kind: .measure, value: 640, unit: .px),
        ],
        palettes: [
            ThemePalette(id: "palette/categorical", label: "Series", light: ["#111111", "#222222", "#333333"],
                         dark: ["#444444", "#555555", "#666666"])
        ],
        styles: [])
    let step = StyleSpacingBinding.token("scale/spacing-3")
    let line = StyleBorderBinding.line(width: "scale/none", color: "color/rule", style: .dashed)
    theme.styles = DocumentStyleRole.allCases.map { role in
        guard role != .paper else { return ThemeRoleStyle(role: .paper, foregroundRef: "color/paper") }
        let allowed = role.properties
        func when<Value>(_ property: DocumentStyleProperty, _ value: Value) -> Value? { allowed.contains(property) ? value : nil }
        let text = SemanticTextOverrides(
            weight: when(.weight, .semibold), slant: when(.slant, .italic), decoration: when(.decoration, .underline))
        let layout = SemanticLayoutBindings(
            leadingRef: when(.leading, "scale/leading"), measureRef: when(.measure, "scale/measure"),
            alignment: when(.alignment, .center), firstLineIndent: when(.firstLineIndent, step), before: when(.before, .zero),
            after: when(.after, step), indent: when(.indent, step), itemSpacing: when(.itemSpacing, .zero),
            markerPosition: when(.markerPosition, StyleMarkerPosition.allCases.last!))
        let box = SemanticBoxBindings(
            paddingBlock: when(.padding, step), paddingInline: when(.padding, .zero), borderTop: when(.border, line),
            borderEnd: when(.border, role.isDiagramPart ? line : .zero),
            borderBottom: when(.border, line), borderStart: role.isDiagramPart ? when(.border, line) : nil,
            radius: when(.radius, step))
        return ThemeRoleStyle(
            role: role, fontRef: when(.font, role == .body ? "font/body" : "font/alt.x"),
            foregroundRef: when(.foreground, "color/ink"), sizeRef: when(.size, "scale/big"),
            surfaceRef: when(.surface, "surface/fade"), text: text.properties.isEmpty ? nil : text,
            layout: layout.properties.isEmpty ? nil : layout,
            marker: allowed.contains(.markerKind) ? StyleMarkerKind.allCases.last { $0.isAllowed(for: role) } : nil,
            paletteRef: when(.palette, "palette/categorical"), box: box.properties.isEmpty ? nil : box)
    }
    #expect(theme.styles.count > (base.styles.count))
    return try theme.validated()
}

/// The theme with aliases replaced and its lists in a fixed order: everything a document can show.
private func canonical(_ theme: StyleTheme) -> StyleTheme {
    var theme = theme
    theme.colors = theme.colors.map {
        ThemeColor(id: $0.id, label: $0.label, light: theme.color($0.id, mode: .light)!, dark: theme.color($0.id, mode: .dark)!)
    }.sorted { $0.id < $1.id }
    theme.fonts.sort { $0.id < $1.id }
    theme.surfaces.sort { $0.id < $1.id }
    theme.palettes.sort { $0.id < $1.id }
    theme.scales = theme.scales.map { ThemeScale(id: $0.id, label: $0.label, kind: $0.kind, value: $0.value, unit: $0.unit) }
        .sorted { $0.id < $1.id }
    theme.styles.sort { $0.role.rawValue < $1.role.rawValue }
    theme.formatVersion = 0
    return theme
}

@Test func everyThemeOpensAsAStyleWithoutLoss() throws {
    let themes = try BuiltinThemes.all + BuiltinThemes.readerPresets + [fullTheme()]
    #expect(themes.count == 11)
    for theme in themes {
        var personal = theme
        personal.origin = .personal
        personal.revision = 7
        let style = try StyleDocument.open(personal.jsonData())
        #expect(style.id == theme.id)
        #expect(style.revision == 7)
        // Through the file and back.
        let compiled = try StyleDocument.decode(style.data()).compile()
        #expect(canonical(compiled.theme) == canonical(personal), "\(theme.name)")
        #expect(compiled.diagnostics.filter { $0.code == "property-not-allowed" } == [], "\(theme.name)")
        let expected = try ResolvedTheme(personal)
        for mode in ThemeMode.allCases {
            #expect(CSSThemeProjector.stylesheet(for: compiled.resolved, mode: mode)
                == CSSThemeProjector.stylesheet(for: expected, mode: mode), "\(theme.name)")
            #expect(DOCXThemeProjector.parts(for: compiled.resolved, mode: mode).styles
                == DOCXThemeProjector.parts(for: expected, mode: mode).styles, "\(theme.name)")
        }
        #expect(TypstThemeProjector.module(for: compiled.resolved).source == TypstThemeProjector.module(for: expected).source)
    }
}

@Test func aBuiltInThemeGivesANewStyle() throws {
    let theme = BuiltinThemes.all[0]
    let style = try StyleDocument(theme: theme)
    #expect(style.id != theme.id)
    #expect(style.basedOn == ThemeBasedOn(id: theme.id, revision: theme.revision))
    #expect(try style.theme().origin == .personal)
    let compiled = try style.compile()
    #expect(try compiled.resolved.styleIdentity == ResolvedTheme(compiled.theme).styleIdentity)
}

@Test func aProjectFileOpensWithTheSameIDEveryTime() throws {
    let library = try StyleLibrary.create(at: temporaryFolder())
    defer { try? FileManager.default.removeItem(at: library.directory) }
    try library.add("petrol", sources: Petrol.sources())
    let data = try library.exportData("petrol")
    let style = try StyleDocument.open(data)
    #expect(try StyleDocument.open(data) == style)
    #expect(style.name == "petrol")
    // The project renders as before; only its identity differs.
    let compiled = try style.compile()
    let before = try Petrol.compile()
    #expect(compiled.theme.styles == before.theme.styles)
    #expect(compiled.theme.scales == before.theme.scales)
    #expect(compiled.tiles == before.tiles)
    #expect(compiled.theme.id == style.id)
}

@Test func theFileKeepsWhatItDoesNotKnow() throws {
    guard case .object(var root) = try JSONValue(data: petrol().data()) else { return }
    root["later"] = .object(["field": .number(1)])
    try root["tokens"]!.set(["$extensions"], to: .object(["other.tool": .string("kept")]))
    let style = try StyleDocument.decode(JSONEncoder().encode(JSONValue.object(root)))
    let saved = try JSONValue(data: style.data())
    #expect(saved["later"] == root["later"])
    #expect(saved["tokens"]?["$extensions"]?["other.tool"]?.stringValue == "kept")
    #expect(saved["pageStyle"]?.stringValue == BuiltinPageStyles.a4Report.id.uuidString.lowercased())
    #expect(style.pageStyle == BuiltinPageStyles.a4Report)
    #expect(try StyleDocument.decode(style.data()).data() == style.data())
}

@Test func damagedAndNewerFilesAreRefused() throws {
    guard case .object(let root) = try JSONValue(data: petrol().data()) else { return }
    func open(_ change: (inout [String: JSONValue]) throws -> Void) throws -> StyleDocument {
        var root = root
        try change(&root)
        return try StyleDocument.open(JSONEncoder().encode(JSONValue.object(root)))
    }
    #expect(throws: StyleDocumentError.newerFormat("swift-styles.styledoc/2")) {
        try open { $0["format"] = .string("swift-styles.styledoc/2") }
    }
    #expect(throws: StyleDocumentError.newerFormat("swift-styles.stylesheet/3")) {
        try open { try $0["styles"]!.set(["format"], to: .string("swift-styles.stylesheet/3")) }
    }
    #expect(throws: StyleDocumentError.unreadable("id")) { try open { $0["id"] = nil } }
    #expect(throws: StyleDocumentError.unreadable("history")) { try open { $0["history"] = .array([.string("1")]) } }
    #expect(throws: StyleDocumentError.unreadable("revision")) { try open { $0["revision"] = .number(1.5) } }
    #expect(throws: StyleDocumentError.invalidIdentity) { try open { $0["name"] = .string("  ") } }
    #expect(throws: StyleDocumentError.invalidPageStyle(BuiltinPageStyles.a4Report.id)) { try open { $0["pageStyles"] = nil } }
    #expect(throws: StyleDocumentError.self) { try open { try $0["styles"]!.set(["assignments"], to: .object([:])) } }
    #expect(throws: StyleDocumentError.unreadable("no JSON object")) { try StyleDocument.open(Data("PK".utf8)) }
    #expect(throws: StyleDocumentError.tooLarge) {
        try StyleDocument.open(Data(repeating: 32, count: StyleDocument.maximumBytes + 1))
    }
}

@Test func aLibraryReportsNewerStylesAndKeepsConflicts() throws {
    let library = StyleDocumentLibrary(root: temporaryFolder())
    defer { try? FileManager.default.removeItem(at: library.root) }
    let first = try library.save(petrol())
    #expect(first.revision == 1)
    #expect(try library.compare(first) == .same)

    // Another app hands over a later revision: it is reported, and replaced only on request.
    var later = first
    for index in 2...5 {
        var edited = later
        edited.summary = "Changed elsewhere \(index)"
        later = try edited.nextRevision(after: later)
    }
    #expect(try library.add(later) == .newer(than: 1))
    #expect(try library.style(first.id) == first)
    #expect(try library.add(later, replacing: true) == .newer(than: 1))
    #expect(try library.style(first.id) == later)
    #expect(try library.compare(first) == .older(than: 5))
    var other = later
    other.summary = "Changed here"
    #expect(try library.compare(other) == .diverged)
    #expect(throws: StyleDocumentError.revisionConflict(expected: 1, found: 5)) { try library.save(first) }

    // Rename, duplicate, remove.
    later.name = "Petrol / Blau"
    let renamed = try library.save(later)
    #expect(try renamed.theme().name == "Petrol / Blau")
    #expect(renamed.suggestedFileName == "Petrol - Blau.styledoc")
    let copy = try library.save(renamed.customizedCopy())
    #expect(copy.basedOn == ThemeBasedOn(id: first.id, revision: 6))
    #expect(library.styles().map(\.name) == ["Petrol / Blau", "Petrol / Blau Copy"])
    try library.remove(first.id)
    #expect(library.styles().map(\.id) == [copy.id])

    // A file that can't be read is listed and never overwritten.
    try Data("{}".utf8).write(to: library.url(of: copy.id))
    #expect(library.unreadableFiles() == ["\(copy.id.uuidString.lowercased()).styledoc"])
    #expect(throws: StyleDocumentError.self) { try library.save(copy) }
}

@Test func copiesChangedSeparatelyAreNotNewer() throws {
    let mine = StyleDocumentLibrary(root: temporaryFolder())
    let theirs = StyleDocumentLibrary(root: temporaryFolder())
    defer { for library in [mine, theirs] { try? FileManager.default.removeItem(at: library.root) } }
    func edit(_ summary: String, in library: StyleDocumentLibrary, id: UUID) throws -> StyleDocument {
        var style = try #require(try library.style(id))
        style.summary = summary
        return try library.save(style)
    }

    // Both start from revision 1. One app saves once, the other twice.
    let first = try mine.save(petrol())
    #expect(try theirs.add(first) == .unknown)
    let own = try edit("Mine", in: mine, id: first.id)
    _ = try edit("Theirs", in: theirs, id: first.id)
    let other = try edit("Theirs again", in: theirs, id: first.id)
    #expect((own.revision, other.revision) == (2, 3))
    #expect(try mine.compare(other) == .diverged)
    #expect(try theirs.compare(own) == .diverged)
    #expect(try mine.add(other) == .diverged)
    #expect(try mine.style(first.id) == own)

    // A version made from the stored one is newer. The history survives the file and isn't part of the digest.
    let next = try edit("Theirs, third", in: theirs, id: first.id)
    #expect(try mine.add(other, replacing: true) == .diverged)
    let received = try StyleDocument.decode(next.data())
    #expect(received.history == next.history && received.history.count == 3)
    #expect(try mine.compare(received) == .newer(than: 3))
    #expect(try theirs.compare(other) == .older(than: 4))
    #expect(try received.nextRevision(after: received).contentDigest() == received.contentDigest())

    // Same revision and different pasts: saving one over the other is refused.
    var stranger = try first.nextRevision(after: first)
    stranger.summary = "Elsewhere"
    stranger = try stranger.nextRevision(after: stranger)
    #expect(stranger.revision == other.revision)
    #expect(throws: StyleDocumentError.revisionConflict(expected: 3, found: 3)) { try mine.save(stranger) }

    // Going back to an earlier content is a newer version, and the history has an end.
    let back = try edit("Theirs", in: theirs, id: first.id)
    #expect(try theirs.compare(next) == .older(than: back.revision))
    #expect(try theirs.compare(first) == .older(than: back.revision))
    for index in 0..<StyleDocument.maximumHistory { _ = try edit("Edit \(index)", in: theirs, id: first.id) }
    #expect(try theirs.style(first.id)?.history.count == StyleDocument.maximumHistory)
    #expect(try theirs.compare(first) == .diverged)
    #expect(received.customizedCopy().history.isEmpty)
}

@Test func theStudioEditsAStyleFromATheme() throws {
    let library = StyleDocumentLibrary(root: temporaryFolder())
    defer { try? FileManager.default.removeItem(at: library.root) }
    let style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))
    var session = StyleStudioSession(style: style)
    #expect(session.preview().canApply)
    let roles = try session.draft.roleStudio()
    #expect(roles.candidates(for: .weight) == StyleFontWeight.allCases.map(\.rawValue))
    #expect(!roles.candidates(for: .marker, role: .orderedList).contains(StyleMarkerKind.disc.rawValue))
    try session.draft.setRoleProperty(.alignment, for: .paragraph, to: .value("center"))
    try session.draft.setStyleProperty(.weight, of: "heading-1", to: .value("medium"))
    try session.draft.setColor("color.ink", mode: .light, hex: "#010203")
    #expect(throws: (any Error).self) { try session.draft.setStyleProperty(.weight, of: "heading-1", to: .value("heavy")) }
    let saved = try library.apply(session)
    #expect(saved.revision == 2)
    let theme = try saved.theme()
    #expect(theme.style(for: .paragraph)?.layout?.alignment == .center)
    #expect(theme.style(for: .h1)?.text?.weight == .medium)
    #expect(theme.color("color/ink", mode: .light) == "#010203")
    #expect(throws: StyleDocumentError.revisionConflict(expected: 1, found: 2)) { try library.apply(session) }
}

@Test func newPropertiesMarkAnOldProjectAsExtended() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setStyleProperty(.spaceBefore, of: "headline", to: .value("space.paragraph"))
    #expect(draft.sources.styles["format"]?.stringValue == StyleSheetDocument.format)
    try draft.setStyleProperty(.slant, of: "headline", to: .value("italic"))
    #expect(draft.sources.styles["format"]?.stringValue == StyleSheetDocument.extendedFormat)
    #expect(try draft.sources.compile().theme.style(for: .h1)?.text?.slant == .italic)
    try draft.undo()
    #expect(draft.sources.styles["format"]?.stringValue == StyleSheetDocument.format)
}
