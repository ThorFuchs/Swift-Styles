// SPDX-License-Identifier: Apache-2.0
// Edits and saves a style file in Style Studio, then opens the export sheet for it.
#if os(macOS)
import AppKit
import DocumentStyles
import DocumentStyleTokens
import DocumentStylesUI
import SwiftUI

/// The split views and their columns that reach over the left or right edge of the window.
@MainActor
func columnsOutside(_ window: NSWindow) -> [String] {
    guard let content = window.contentView else { return ["no content"] }
    var splits: [NSSplitView] = []
    func collect(_ view: NSView) {
        if let split = view as? NSSplitView { splits.append(split) }
        view.subviews.forEach(collect)
    }
    collect(content)
    guard !splits.isEmpty else { return ["no split view"] }
    var outside: [String] = []
    for split in splits {
        let columns: [NSView] = split.arrangedSubviews.filter { !split.isSubviewCollapsed($0) }
        for view in [split as NSView] + columns {
            let frame: NSRect = view.convert(view.bounds, to: nil)
            if frame.minX < -1 || frame.maxX > content.bounds.width + 1 {
                outside.append("\(Int(frame.minX))...\(Int(frame.maxX))")
            }
        }
    }
    return outside
}

/// A style that names only families offers its fonts for a file, and goes back to the family.
@MainActor
private func checkFonts(_ model: StyleStudioModel, in window: NSWindow) async throws {
    model.section = .fonts
    await pause(800)
    check(axPressSegment("Use", in: AXUIElementCreateApplication(getpid())), "the part “Use” of Font Studio can be chosen")
    await pause(800)
    let shown = Set(tree(window).map(\.identifier))
    let missing = model.fontSelectors.filter { !shown.contains("font-studio.selector.\($0)") }
    check(!model.fontSelectors.isEmpty && missing.isEmpty, "Font Studio lists every font of a built-in style",
          missing.joined(separator: ", "))
    capture(window, "style-file-fonts-use")
    guard let selector = model.fontSelectors.first else { return }
    let before = model.sources
    let bytes = Data("a file".utf8)
    let face = FontStudioFace(
        origin: .personal, familyID: "own", familyName: "Own Sans", faceID: "Own-Regular", file: "Own.ttf",
        sha256: ResourceDigest.sha256(bytes), faceIndex: 0, weight: 400, style: "normal", license: "OFL-1.1",
        provenance: "https://example.org")
    model.edit { try $0.bindFont(selector, to: face) }
    await pause(500)
    check(model.canApply && model.sources.fontBindings[selector]?.sha256 == face.sha256, "a font file can take a family's place",
          model.message ?? "")
    capture(window, "style-file-fonts-bound")
    model.edit { try $0.removeFontBinding(selector) }
    check(model.sources == before, "the family comes back", model.message ?? "")
}

/// Presses the segment of a segmented control with this title.
private func axPressSegment(_ title: String, in element: AXUIElement, depth: Int = 0) -> Bool {
    guard depth < 80 else { return false }
    if axString(element, "AXRole") == "AXRadioButton",
       [axString(element, "AXTitle"), axString(element, "AXDescription")].contains(title) {
        return AXUIElementPerformAction(element, "AXPress" as CFString) == .success
    }
    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children) == .success,
          let list = children as? [AXUIElement] else { return false }
    return list.contains { axPressSegment(title, in: $0, depth: depth + 1) }
}

/// The texts of the title bar. SwiftUI shows a navigation title there without setting the window's `title`.
@MainActor
func titleTexts(_ window: NSWindow) -> [String] {
    var texts = [window.title, window.contentViewController?.title ?? ""]
    func collect(_ view: NSView) {
        if view === window.contentView { return }
        if let field = view as? NSTextField { texts.append(field.stringValue) }
        texts += [attribute(view, "accessibilityTitle"), attribute(view, "accessibilityValue")].compactMap { $0 as? String }
        view.subviews.forEach(collect)
    }
    if let frame = window.contentView?.superview { collect(frame) }
    return texts.filter { !$0.isEmpty }
}

@MainActor
func checkStyleFile() async throws {
    let root = output.appendingPathComponent("styles")
    try? FileManager.default.removeItem(at: root)
    let library = StyleDocumentLibrary(root: root)
    let style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))
    let model = try StyleStudioModel(styles: library, style: style.id)
    let fonts = FontSessionModel(studio: nil, files: nil)
    let window = NSWindow(contentViewController: {
        let controller = NSHostingController(rootView: StyleStudioView(model: model, fonts: fonts).frame(minHeight: 600))
        controller.sceneBridgingOptions = [.toolbars, .title]
        return controller
    }())
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.setContentSize(NSSize(width: 1024, height: 676))
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    await pause(1000)
    model.edit { try $0.setColor("color.ink", mode: .light, hex: "#010203") }
    await key("s", code: 1, .command, in: window)
    let saved = try library.style(style.id)
    check(saved?.revision == 2, "Command-S saves a style file", model.message ?? "revision \(saved?.revision ?? -1)")
    try await checkPalettes(model, in: window)
    // A laptop screen, then a window without room for the preview.
    for width in [1024, 900] as [CGFloat] {
        window.setContentSize(NSSize(width: width, height: 676))
        for section in [StyleStudioSection.styles, .colors, .palettes, .scale, .surfaces] {
            model.section = section
            await pause(800)
            let outside = columnsOutside(window)
            let shown: CGFloat = window.contentView?.bounds.width ?? 0
            check(shown == width && outside.isEmpty,
                  "Style Studio, \(section.title): every column is inside a window of \(Int(width)) points",
                  "window \(shown), \(outside)")
            capture(window, "style-file-\(Int(width))-\(section.rawValue)")
        }
    }
    try await checkFonts(model, in: window)
    // In a narrow window the preview takes the place of the sidebar.
    model.section = .styles
    await key("i", code: 34, [.command, .option], in: window)
    await pause(800)
    let narrow = columnsOutside(window)
    check(narrow.isEmpty, "Style Studio with the preview is inside a window of 900 points", "\(narrow)")
    check(tree(window).contains { $0.label == "Light preview" }, "the preview opens in a narrow window")
    capture(window, "style-file-900-preview")
    let titles = titleTexts(window)
    let id = style.id.uuidString.lowercased()
    check(titles.contains(style.name), "the window of a style file shows the style's name", titles.joined(separator: "; "))
    check(!titles.contains { $0.lowercased().contains(id) } && !tree(window).contains { $0.label.lowercased().contains(id) },
          "the window doesn't show the style's ID", titles.joined(separator: "; "))

    let sheet = NSWindow(contentViewController: NSHostingController(rootView: StyleExportView(style: style)))
    sheet.styleMask = [.titled, .closable, .resizable]
    sheet.isReleasedWhenClosed = false
    sheet.setContentSize(NSSize(width: 520, height: 560))
    sheet.makeKeyAndOrderFront(nil)
    defer { sheet.close() }
    await pause(1500)
    let nodes = tree(sheet)
    for id in ["style-export.format", "style-export.mode", "style-export.page-style"] {
        check(nodes.contains { $0.identifier == id }, "\(id) is reachable", nodes.map(\.identifier).filter { !$0.isEmpty }.joined(separator: ", "))
    }
    check(nodes.contains { $0.label.contains("LibreOffice") || $0.label.contains("fonts are named") },
          "the export sheet says what differs", nodes.map(\.label).filter { !$0.isEmpty }.prefix(20).joined(separator: "; "))
    capture(sheet, "style-export")
}
#endif
