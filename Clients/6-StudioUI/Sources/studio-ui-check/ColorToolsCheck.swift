// SPDX-License-Identifier: Apache-2.0
// Opens palettes and gradients in Style Studio and the gradient and mesh editors on their own.
#if os(macOS)
import AppKit
import DocumentStyles
import DocumentStyleTokens
import DocumentStylesUI
import SwiftUI

@MainActor
private func unnamedControls(_ window: NSWindow) -> String {
    tree(window)
        .filter { controlRoles.contains($0.role) && !windowButtons.contains($0.subrole) && $0.label.trimmingCharacters(in: .whitespaces).isEmpty }
        .map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", ")
}

@MainActor
private func checkControls(_ window: NSWindow, _ name: String, _ identifiers: [String]) {
    let found = Set(tree(window).map(\.identifier))
    let missing = identifiers.filter { !found.contains($0) }
    check(missing.isEmpty, "\(name): its controls are reachable", "missing \(missing); found \(found.filter { !$0.isEmpty }.sorted())")
    let unnamed = unnamedControls(window)
    check(unnamed.isEmpty, "\(name): every control has an accessible name", unnamed)
}

/// Palettes and backgrounds of a style file.
@MainActor
func checkPalettes(_ model: StyleStudioModel, in window: NSWindow) async throws {
    var palette = "", fill = ""
    model.edit { palette = try $0.addPalette("Series", ColorHarmony.triadic.swatches(base: "#0F666E", count: 6)) }
    model.edit { try $0.setRoleProperty(.palette, for: .diagram, to: .value(palette)) }
    model.edit {
        fill = try $0.addFill("Quote", start: StudioSwatch(light: "#DDEEEE", dark: "#103038"),
                              end: StudioSwatch(light: "#F4E8DC", dark: "#382818"))
    }
    model.edit { try $0.setRoleProperty(.surface, for: .quote, to: .value(fill)) }
    check(model.canApply, "a style with a new palette and gradient can be saved", model.message ?? "\(model.preview.diagnostics)")
    check(model.preview.compiled?.theme.palettes.contains { $0.label == "Series" && $0.light.count == 6 } == true,
          "the new palette is part of the theme")
    model.section = .palettes
    await pause(800)
    checkControls(window, "Palettes", ["palette.new", "palette.name", "harmony.kind", "harmony.use", "palette.remove"])
    check(axPress("palette.new", in: AXUIElementCreateApplication(getpid())), "New Palette can be pressed")
    await pause(500)
    check(model.palettes.palettes.contains { $0.label == "New Palette" }, "New Palette adds a palette", model.message ?? "")
    model.undo()
    model.section = .surfaces
    await pause(800)
    checkControls(window, "Surfaces", ["surface.new"])
    check(axPress("surface.new", in: AXUIElementCreateApplication(getpid())), "New Background can be pressed")
    await pause(600)
    check(model.palettes.fills.contains { $0.label == "New Background" }, "New Background adds a color", model.message ?? "")
    checkControls(window, "Background", ["fill.name", "fill.gradient", "fill.remove"])
    model.undo()
}

private struct Editors: View {
    @State var gradient: StudioGradient
    @State var mesh: StudioMesh

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            // A host may draw the preview itself.
            GradientEditor($gradient, preview: { GradientView($0) }, onEditingChanged: { _ in })
            MeshEditor($mesh)
        }
        .padding(20)
    }
}

/// The two editors that a host uses without Style Studio.
@MainActor
func checkPaintEditors() async throws {
    guard let presets = ColorPresets.bundled, let gradient = presets.gradients.first?.gradient, let first = presets.meshes.first else {
        return check(false, "the bundled presets can be read")
    }
    let editors = Editors(gradient: gradient, mesh: try presets.mesh(first.id, page: "#FFFFFF"))
    let window = NSWindow(contentViewController: NSHostingController(rootView: editors))
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.setContentSize(NSSize(width: 980, height: 640))
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    await pause(1200)
    checkControls(window, "Gradient editor", ["gradient.color", "gradient.add", "gradient.shape"])
    checkControls(window, "Mesh editor", ["mesh.color", "mesh.reset", "mesh.generate"])
    let labels = Set(tree(window).map(\.label))
    check(StudioMesh.names.allSatisfy(labels.contains), "every mesh point is reachable", "\(labels.sorted())")
    capture(window, "paint-editors")
}
#endif
