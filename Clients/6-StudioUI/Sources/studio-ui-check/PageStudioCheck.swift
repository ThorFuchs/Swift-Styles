// SPDX-License-Identifier: Apache-2.0
// Opens a Page Studio window: built-in styles stay, a copy is edited, undone and saved with the
// keyboard, a second window can't overwrite it, and every setting has an accessible name.
#if os(macOS)
import AppKit
import DocumentStyles
import DocumentStylesUI
import SwiftUI

/// The window as the screen shows it. A cached view leaves out the sidebar and the inspector, whose
/// material the window server draws. Without the right to record the screen it falls back to that.
@MainActor
func capture(_ window: NSWindow, _ name: String) {
    let file = output.appendingPathComponent("\(name).png")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
    try? FileManager.default.removeItem(at: file)
    try? process.run()
    if process.isRunning { process.waitUntilExit() }
    if !FileManager.default.fileExists(atPath: file.path) { snapshot(window, name) }
}

@MainActor
func checkPageStudio() async throws {
    let root = output.appendingPathComponent("page-styles")
    try? FileManager.default.removeItem(at: root)
    let library = PageStyleLibrary(root: root)
    let model = PageStudioModel(library: library, selection: BuiltinPageStyles.book.id)
    let controller = NSHostingController(rootView: PageStudioView(model: model).frame(minWidth: 1100, minHeight: 700))
    controller.sceneBridgingOptions = [.toolbars, .title]
    let window = NSWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.setFrame(NSRect(x: 60, y: 60, width: 1280, height: 780), display: true)
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    await pause(1200)

    let builtin = tree(window)
    capture(window, "page-studio-builtin")
    check(builtin.contains { $0.identifier == "page-studio.duplicate" }, "a built-in page style offers a copy to edit")
    check(builtin.contains { $0.label.contains("Page 4") && $0.label.contains("header Document Title") },
          "each sample page says its header", builtin.map(\.label).filter { $0.hasPrefix("Page ") }.joined(separator: "; "))

    await key("d", code: 2, .command, in: window)
    check(model.isEditable && model.studio.styles.count == 4 && library.personalStyles().isEmpty,
          "Command-D makes a copy that isn't saved yet", model.message ?? model.style.name)
    model.edit { $0.columns.count = 2 }
    await key("z", code: 6, .command, in: window)
    check(model.style.columns.count == 1, "Command-Z undoes in Page Studio")
    model.edit { $0.margins.inside = .mm(400) }
    await key("s", code: 1, .command, in: window)
    check(library.personalStyles().isEmpty && !model.spreads.isEmpty, "margins without room for text are not saved")
    check(tree(window).contains { $0.identifier == "page-studio.message" || $0.label.contains("too little room") },
          "the window says why it can't save")
    model.undo()
    model.edit { $0.watermark = PageWatermark(text: "Draft") }
    model.edit { $0.header?.recto.inside = [.text("Words"), .pageCount] }
    await pause()
    await key("s", code: 1, .command, in: window)
    check(library.personalStyles().map(\.revision) == [1] && !model.hasUnsavedChanges, "Command-S saves the page style",
          model.message ?? "\(library.personalStyles().map(\.name))")

    let other = PageStudioModel(library: library, selection: model.style.id)
    other.edit { $0.columns.count = 3 }
    model.edit { $0.columns.count = 2 }
    check(model.save() && !other.save() && (other.message ?? "").contains("Another window saved"),
          "a second window cannot overwrite a page style", other.message ?? "no message")

    model.edit { $0.blank.footer = .value(PageRunningText(PageBand(center: [.text("Empty")]))) }
    for section in PageStudioSection.allCases {
        model.section = section
        await pause(600)
        let nodes = tree(window)
        let controls = nodes.filter { controlRoles.contains($0.role) && !windowButtons.contains($0.subrole) }
        let unnamed = controls.filter { $0.label.trimmingCharacters(in: .whitespaces).isEmpty }
        check(!controls.isEmpty && unnamed.isEmpty, "Page Studio, \(section.title): every control has an accessible name",
              unnamed.map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", "))
        capture(window, "page-studio-\(section.rawValue)")
    }
    model.mode = .dark
    await pause()
    capture(window, "page-studio-dark")
}
#endif
