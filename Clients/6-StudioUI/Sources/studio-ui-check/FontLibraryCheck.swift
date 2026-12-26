// SPDX-License-Identifier: Apache-2.0
// Opens the font library's window in every part on a library in the output folder: favorites, a
// collection, the system's fonts, a Google Fonts catalog from a file, a family to load and the details.
#if os(macOS)
import AppKit
import FontLibrary
import FontLibraryUI
import ResourceDelivery
import SwiftUI

@MainActor
func checkFontLibrary(_ fonts: [URL]) async throws {
    let root = output.appendingPathComponent("font-library")
    try? FileManager.default.removeItem(at: root)
    let store = FontAssetStore(root: root)
    let menu = "https://fonts.gstatic.com/s/demo/v1/menu.ttf"
    let google = GoogleFontFamily(
        family: "Demo Google", category: "serif", variants: ["regular", "700"], subsets: ["latin"], version: "v1",
        lastModified: "2026-01-01", files: ["regular": "https://fonts.gstatic.com/s/demo/v1/a.ttf"], menu: menu)
    // The preview of the catalog family is already there, so nothing is fetched.
    if let name = GoogleFontsMenuFonts.fileName(for: google),
       let small = fonts.first(where: { ((try? Data(contentsOf: $0).count) ?? .max) < GoogleFontsMenuFonts.maximumBytes }) {
        try Data(contentsOf: small).write(to: store.directory("MenuFonts").appendingPathComponent(name))
    }
    let cache = GoogleFontsCatalogCache(url: root.appendingPathComponent("catalog.json"))
    try cache.save([google])
    let model = FontLibraryModel(
        index: FontLibraryIndex(store: store), keychainService: "org.example.studio-ui-check.unused", catalogCache: cache)
    let added = model.importFiles(fonts)
    check(!added.isEmpty && model.failure == nil, "font files are imported", model.failure ?? "no faces")
    guard let first = added.first else { return }
    let family = first.familyName
    model.setFavorite(true, for: model.faces(of: family))
    let collection = model.createCollection(named: "Books")
    if let collection { model.add(model.faces(of: family), toCollection: collection.id) }
    check(FontLibraryIndex(store: store).organization == model.organization, "favorites and collections are saved")

    // A family to load that the library doesn't have yet.
    let extra = try Data(contentsOf: fonts[0]) + Data([0, 0, 0, 0])
    let notice = Data("SIL Open Font License 1.1".utf8)
    let index = try ResourceIndex(provider: "demo-fonts", packs: [
        ResourcePack(id: "demo", title: "Demo Family", group: "sans", version: "1", license: "OFL-1.1", files: [
            ResourceFile(path: "Demo.\(fonts[0].pathExtension)", sha256: FontAssetStore.sha256(extra), bytes: extra.count, role: "font"),
            ResourceFile(path: "OFL.txt", sha256: FontAssetStore.sha256(notice), bytes: notice.count, role: "notice"),
        ]),
    ])
    let loadable = LoadableFontsModel(
        library: model, index: index, folder: root.appendingPathComponent("Loaded"),
        source: SlowSource(content: [FontAssetStore.sha256(extra): extra, FontAssetStore.sha256(notice): notice]),
        origin: "Example Fonts")

    var sections: [(String, FontLibrarySection)] = [
        ("library", .library), ("all", .all), ("system", .system), ("google", .google), ("loadable", .loadable),
        ("recent", .recent), ("favorites", .favorites),
    ]
    if let collection { sections.append(("collection", .collection(collection.id))) }
    for (name, section) in sections {
        let selects = [.library, .all, .favorites].contains(section)
        let window = show(FontLibraryStudio(
            model: model, loadable: loadable, section: section, family: selects ? family : nil,
            note: "Exports contain these fonts."))
        await pause(900)
        let nodes = tree(window)
        let labels = nodes.map(\.label)
        let unnamed = nodes.filter {
            controlRoles.contains($0.role) && !windowButtons.contains($0.subrole)
                && $0.label.trimmingCharacters(in: .whitespaces).isEmpty
        }
        check(unnamed.isEmpty, "font library, \(name): every control has an accessible name",
              unnamed.map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", "))
        capture(window, "font-library-\(name)")
        let outside = columnsOutside(window)
        check(outside.isEmpty, "font library, \(name): every column is inside the window", "\(outside)")
        switch section {
        case .library:
            check(nodes.contains { $0.identifier == "font-library.favorite" && $0.label.contains("Remove") },
                  "the inspector shows a favorite")
            check(axPress("font-library.details", in: AXUIElementCreateApplication(getpid())), "the details can be opened")
            await pause(1500)
            check(tree(window).contains { $0.identifier == "font-library.back" }, "the details replace the list")
            capture(window, "font-library-details")
            let details = columnsOutside(window)
            check(details.isEmpty, "font library, details: every column is inside the window", "\(details)")
            await narrow(window)
        case .favorites, .collection:
            check(labels.contains { $0.hasPrefix(family) }, "the family is listed under \(name)")
        case .google:
            check(labels.contains { $0.hasPrefix("Demo Google") }, "the catalog is listed without a key")
        case .loadable:
            check(axPress("font-library.load.demo", in: AXUIElementCreateApplication(getpid())), "a family can be loaded")
            for _ in 0..<20 where loadable.state(of: loadable.packs[0]) != .loaded { await pause(300) }
            check(loadable.state(of: loadable.packs[0]) == .loaded, "a loaded family is in the library",
                  "\(loadable.state(of: loadable.packs[0]))")
            capture(window, "font-library-loaded")
            try await loadable.remove(loadable.packs[0])
            check(model.faces.count == added.count, "removing it leaves the other fonts")
        default: break
        }
        window.close()
    }
}

/// In a narrow window the inspector takes the place of the sidebar.
@MainActor
private func narrow(_ window: NSWindow) async {
    window.setContentSize(NSSize(width: 900, height: 676))
    await pause(1000)
    let closed = columnsOutside(window)
    check(closed.isEmpty, "font library, 900 points: every column is inside the window", "\(closed)")
    capture(window, "font-library-900")
    await key("i", code: 34, [.command, .option], in: window)
    await pause(1000)
    let open = columnsOutside(window)
    check(open.isEmpty, "font library, 900 points with the inspector: every column is inside the window", "\(open)")
    check(tree(window).contains { $0.identifier == "font-library.favorite" }, "the inspector opens in a narrow window")
    capture(window, "font-library-900-inspector")
}

@MainActor
private func show(_ view: some View) -> NSWindow {
    let controller = NSHostingController(rootView: view)
    controller.sceneBridgingOptions = [.toolbars, .title]
    let window = NSWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.setFrame(NSRect(x: 60, y: 60, width: 1180, height: 740), display: true)
    window.makeKeyAndOrderFront(nil)
    return window
}
#endif
