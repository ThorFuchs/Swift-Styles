// SPDX-License-Identifier: Apache-2.0
// Edits and saves a style file in Style Studio, then opens the export sheet for it.
#if os(macOS)
import AppKit
import DocumentStyles
import DocumentStyleTokens
import DocumentStylesUI
import SwiftUI

@MainActor
func checkStyleFile() async throws {
    let root = output.appendingPathComponent("styles")
    try? FileManager.default.removeItem(at: root)
    let library = StyleDocumentLibrary(root: root)
    let style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))
    let model = try StyleStudioModel(styles: library, style: style.id)
    let fonts = FontSessionModel(studio: nil, files: nil)
    let window = NSWindow(contentViewController: {
        let controller = NSHostingController(rootView: StyleStudioView(model: model, fonts: fonts).frame(minWidth: 900, minHeight: 600))
        controller.sceneBridgingOptions = [.toolbars, .title]
        return controller
    }())
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    await pause(1000)
    model.edit { try $0.setColor("color.ink", mode: .light, hex: "#010203") }
    await key("s", code: 1, .command, in: window)
    let saved = try library.style(style.id)
    check(saved?.revision == 2, "Command-S saves a style file", model.message ?? "revision \(saved?.revision ?? -1)")
    capture(window, "style-file")

    let sheet = NSWindow(contentViewController: NSHostingController(rootView: StyleExportView(style: style) { _ in Data() }))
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
