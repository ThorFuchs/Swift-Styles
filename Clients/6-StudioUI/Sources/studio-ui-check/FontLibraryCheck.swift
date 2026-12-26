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
        checkColumns(window, name)
        capture(window, "font-library-\(name)")
        switch section {
        case .library:
            check(nodes.contains { $0.identifier == "font-library.favorite" && $0.label.contains("Remove") },
                  "the inspector shows a favorite")
            check(axPress("font-library.details", in: AXUIElementCreateApplication(getpid())), "the details can be opened")
            await pause(1500)
            check(tree(window).contains { $0.identifier == "font-library.back" }, "the details replace the list")
            checkColumns(window, "details")
            capture(window, "font-library-details")
            try await checkNarrow(window)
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

/// The window in 800 points: without the inspector, then with it in place of the sidebar.
@MainActor
private func checkNarrow(_ window: NSWindow) async throws {
    let app = AXUIElementCreateApplication(getpid())
    window.setContentSize(NSSize(width: 800, height: 676))
    await pause(800)
    checkColumns(window, "details, 800 points", inspector: false)
    capture(window, "font-library-800-details")
    check(axPress("font-library.back", in: app), "the details can be closed")
    await pause(800)
    checkColumns(window, "800 points", inspector: false)
    capture(window, "font-library-800")
    await key("i", code: 34, [.command, .option], in: window)
    await pause(800)
    checkColumns(window, "800 points with the inspector")
    capture(window, "font-library-800-inspector")
    await key("i", code: 34, [.command, .option], in: window)
    await pause(800)
    checkColumns(window, "800 points after closing the inspector", inspector: false)
}

/// Every column is inside the window. The library's inspector shows the star, which must be inside too.
@MainActor
private func checkColumns(_ window: NSWindow, _ name: String, inspector: Bool = true) {
    let outside = columnsOutside(window)
    check(outside.isEmpty, "font library, \(name): every column is inside the window", "\(outside)")
    guard ["library", "details"].contains(name) || name.contains("800") else { return }
    let star = axColumn("font-library.favorite", in: AXUIElementCreateApplication(getpid()))
    if inspector {
        let edges: ClosedRange<CGFloat> = window.frame.minX...window.frame.maxX
        let isInside: Bool = star.map { edges.contains($0.lowerBound) && edges.contains($0.upperBound) } ?? false
        check(isInside, "font library, \(name): the inspector is inside the window", "\(String(describing: star)) in \(edges)")
    } else {
        check(star == nil, "font library, \(name): the inspector is hidden", "\(String(describing: star))")
    }
}

/// The left and right edge of an element on the screen.
private func axColumn(_ identifier: String, in element: AXUIElement, depth: Int = 0) -> ClosedRange<CGFloat>? {
    guard depth < 80 else { return nil }
    if axString(element, "AXIdentifier") == identifier {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXPosition" as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, "AXSize" as CFString, &size) == .success,
              let position, let size else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return origin.x...(origin.x + max(extent.width, 0))
    }
    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children) == .success,
          let list = children as? [AXUIElement] else { return nil }
    for child in list {
        if let found = axColumn(identifier, in: child, depth: depth + 1) { return found }
    }
    return nil
}

@MainActor
private func show(_ view: some View) -> NSWindow {
    let controller = NSHostingController(rootView: view)
    controller.sceneBridgingOptions = [.toolbars, .title]
    let window = NSWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    // A laptop screen.
    window.setContentSize(NSSize(width: 1024, height: 676))
    window.makeKeyAndOrderFront(nil)
    return window
}
#endif
