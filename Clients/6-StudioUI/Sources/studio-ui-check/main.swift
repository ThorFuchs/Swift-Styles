// SPDX-License-Identifier: Apache-2.0
// Opens two Style Studio windows in a real AppKit process and checks them:
// separate drafts, apply with the revision check, keyboard shortcuts, focus, and that every
// control in every section has an accessible name. A third window loads and removes a font family from
// a source in memory; nothing here uses the network.
//
// Usage: studio-ui-check <Examples/Petrol> <output-dir> [--font-root <Swift-Fonts checkout> --font-revision <sha>]
#if os(macOS)
import AppKit
import ApplicationServices
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import DocumentStylesUI
import ResourceDelivery
import SwiftUI

var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    defer { arguments.removeSubrange(index...(index + 1)) }
    return arguments[index + 1]
}
let fontRoot = option("--font-root").map { URL(fileURLWithPath: $0) }
let fontRevision = option("--font-revision") ?? "unknown"
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: studio-ui-check <petrol-dir> <output-dir> [--font-root <dir>]\n".utf8))
    exit(2)
}
let petrol = URL(fileURLWithPath: arguments[0])
let output = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

var results: [(Bool, String)] = []
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    let line = ok ? "PASS \(name)" : "FAIL \(name)\(detail().isEmpty ? "" : ": \(detail())")"
    print(line)
    results.append((ok, line))
}

// MARK: Library with two documents on one style

let sources = try StyleProjectSources(
    resolver: Data(contentsOf: petrol.appendingPathComponent("petrol.resolver.json")),
    resources: Data(contentsOf: petrol.appendingPathComponent("petrol.resources.json")),
    styles: Data(contentsOf: petrol.appendingPathComponent("petrol.styles.json")))
let libraryURL = output.appendingPathComponent("library")
try? FileManager.default.removeItem(at: libraryURL)
let library = try StyleLibrary.create(at: libraryURL)
try library.add("petrol", sources: sources)
try library.assign("report", to: "petrol")
try library.assign("letter", to: "petrol")

var studio: FontStudio?
if let fontRoot,
   let data = try? Data(contentsOf: fontRoot.appendingPathComponent(FontCatalogProjection.file)),
   let projection = try? FontCatalogProjection(data: data) {
    studio = FontStudio(projection: projection, revision: fontRevision)
}

// MARK: App and windows

let app = NSApplication.shared
app.setActivationPolicy(.regular)

@MainActor
func open(_ document: String, fonts: FontSessionModel, at origin: NSPoint) throws -> (StyleStudioModel, NSWindow) {
    let model = try StyleStudioModel(library: library, document: document)
    let controller = NSHostingController(rootView: StyleStudioView(model: model, fonts: fonts)
        .frame(minWidth: 1100, minHeight: 700))
    controller.sceneBridgingOptions = [.toolbars, .title]
    let window = NSWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
    window.setFrame(NSRect(origin: origin, size: NSSize(width: 1180, height: 760)), display: true)
    window.identifier = NSUserInterfaceItemIdentifier("style-studio.\(document)")
    window.makeKeyAndOrderFront(nil)
    return (model, window)
}

@MainActor
func pause(_ milliseconds: Int = 400) async {
    try? await Task.sleep(for: .milliseconds(milliseconds))
}

/// Sends a key to a window as AppKit would for the key window. CI runners often can't activate
/// the app, so key equivalents go through the window's own `performKeyEquivalent`.
@MainActor
func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) async {
    window.makeKeyAndOrderFront(nil)
    // An edit just before enables or disables the button of a shortcut only with the next update of the window.
    await pause()
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        guard let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { continue }
        if type == .keyDown, !flags.intersection([.command, .option, .control]).isEmpty || code == 53 {
            if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        } else {
            window.sendEvent(event)
        }
    }
    await pause()
}

// MARK: Accessibility tree, read in process through the NSAccessibility protocol

struct Node {
    var role: String
    var subrole: String
    var label: String
    var identifier: String
}

@MainActor
func attribute(_ object: NSObject, _ selector: String) -> Any? {
    let name = NSSelectorFromString(selector)
    guard object.responds(to: name) else { return nil }
    return object.perform(name)?.takeUnretainedValue()
}

@MainActor
func walk(_ object: NSObject, depth: Int = 0, into nodes: inout [Node], seen: inout Set<ObjectIdentifier>) {
    guard depth < 80, seen.insert(ObjectIdentifier(object)).inserted else { return }
    let role = attribute(object, "accessibilityRole") as? String ?? ""
    let subrole = attribute(object, "accessibilitySubrole") as? String ?? ""
    var names = [attribute(object, "accessibilityLabel"), attribute(object, "accessibilityTitle")].compactMap { $0 as? String }
    // A search field in a toolbar has no label of its own; VoiceOver reads its placeholder.
    if subrole == "AXSearchField" {
        names += [attribute(object, "accessibilityPlaceholderValue") as? String, (object as? NSTextField)?.placeholderString,
                  (object as? NSTextFieldCell)?.placeholderString].compactMap { $0 }
    }
    let label = names.first { !$0.isEmpty } ?? ""
    let identifier = attribute(object, "accessibilityIdentifier") as? String ?? ""
    if !role.isEmpty { nodes.append(Node(role: role, subrole: subrole, label: label, identifier: identifier)) }
    for child in attribute(object, "accessibilityChildren") as? [Any] ?? [] {
        if let child = child as? NSObject { walk(child, depth: depth + 1, into: &nodes, seen: &seen) }
    }
}

@MainActor
func tree(_ window: NSWindow) -> [Node] {
    var nodes: [Node] = []
    var seen = Set<ObjectIdentifier>()
    walk(window, into: &nodes, seen: &seen)
    if nodes.count < 20, AXIsProcessTrusted() {
        nodes = []
        axWalk(AXUIElementCreateApplication(getpid()), into: &nodes)
    }
    return nodes
}

/// Asks SwiftUI to build its accessibility tree as it does for VoiceOver.
@MainActor
func enableAccessibility() {
    let element = AXUIElementCreateApplication(getpid())
    for name in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
        AXUIElementSetAttributeValue(element, name as CFString, kCFBooleanTrue)
    }
    print("accessibility: process trusted \(AXIsProcessTrusted())")
}

func axString(_ element: AXUIElement, _ name: String) -> String {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return "" }
    return value as? String ?? ""
}

func axWalk(_ element: AXUIElement, depth: Int = 0, into nodes: inout [Node]) {
    guard depth < 80 else { return }
    let label = [axString(element, "AXDescription"), axString(element, "AXTitle")].first { !$0.isEmpty } ?? ""
    nodes.append(Node(role: axString(element, "AXRole"), subrole: axString(element, "AXSubrole"), label: label,
                      identifier: axString(element, "AXIdentifier")))
    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children) == .success,
          let list = children as? [AXUIElement] else { return }
    for child in list { axWalk(child, depth: depth + 1, into: &nodes) }
}

/// Presses the control with this identifier as assistive technology does.
func axPress(_ identifier: String, in element: AXUIElement, depth: Int = 0) -> Bool {
    guard depth < 80 else { return false }
    if axString(element, "AXIdentifier") == identifier {
        return AXUIElementPerformAction(element, "AXPress" as CFString) == .success
    }
    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children) == .success,
          let list = children as? [AXUIElement] else { return false }
    return list.contains { axPress(identifier, in: $0, depth: depth + 1) }
}

/// The window's own title bar buttons are AppKit's, not the studio's.
/// Scroll bar and stepper arrows are parts of AppKit controls that VoiceOver names by their role.
let windowButtons: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton",
                                  "AXIncrementArrow", "AXDecrementArrow", "AXIncrementPage", "AXDecrementPage"]
let controlRoles: Set<String> = ["AXButton", "AXCheckBox", "AXPopUpButton", "AXTextField", "AXIncrementor",
                                 "AXSlider", "AXRadioButton", "AXColorWell", "AXMenuButton", "AXComboBox"]

@MainActor
func snapshot(_ window: NSWindow, _ name: String) {
    guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("\(name).png"))
}

// MARK: A family that the app doesn't contain

/// Serves a pack from memory, slowly enough to see the progress.
struct SlowSource: ResourceSource {
    let content: [String: Data]
    func data(for file: ResourceFile) async throws -> Data {
        try await Task.sleep(for: .seconds(1))
        guard let data = content[file.sha256] else { throw ResourceSourceError.notFound(file.path) }
        return data
    }
}

/// A catalog with one packed family. Its file is a real one from the provider's base bundle.
@MainActor
func deliveryModel(_ face: FontStudioFace, font: Data) throws -> FontSessionModel {
    let notice = Data("Demo license".utf8)
    let catalog = """
        {"schemaVersion": 1, "catalogRevision": "studio-ui-check", "families": [{
          "familyID": "demo", "selector": "demo", "displayName": "Demo Family", "category": "sans", "state": "runtime",
          "runtime": {"pack": "sans", "license": "\(face.license)", "version": "1", "faces": [{
            "faceID": "demo/regular", "path": "demo/Demo.ttf", "sha256": "\(face.sha256)",
            "faceIndex": \(face.faceIndex), "weight": \(face.weight), "style": "\(face.style)"}]}}]}
        """
    let index = try ResourceIndex(provider: "demo-fonts", packs: [
        ResourcePack(id: "demo", title: "Demo Family", group: "sans", version: "1", license: face.license, files: [
            ResourceFile(path: "demo/Demo.ttf", sha256: face.sha256, bytes: font.count, role: "font"),
            ResourceFile(path: "demo/LICENSE.txt", sha256: ResourceDigest.sha256(notice), bytes: notice.count, role: "notice"),
        ]),
    ])
    let store = output.appendingPathComponent("store")
    try? FileManager.default.removeItem(at: store)
    return FontSessionModel(
        studio: FontStudio(projection: try FontCatalogProjection(data: Data(catalog.utf8)),
                           revision: "studio-ui-check"),
        files: nil,
        delivery: ResourceLoader(
            index: index, store: ResourceStore(root: store),
            source: SlowSource(content: [face.sha256: font, ResourceDigest.sha256(notice): notice])))
}

@MainActor
func checkDelivery(_ face: FontStudioFace, font: Data) async throws {
    let fonts = try deliveryModel(face, font: font)
    let controller = NSHostingController(rootView: FontStudioView(fonts: fonts, family: "demo").frame(minWidth: 900, minHeight: 600))
    let window = NSWindow(contentViewController: controller)
    window.isReleasedWhenClosed = false
    window.setFrame(NSRect(x: 60, y: 60, width: 960, height: 660), display: true)
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    await pause(800)
    let before = Set(tree(window).map(\.identifier))
    snapshot(window, "font-delivery-1-offered")
    check(fonts.verified.isEmpty && before.contains("font-studio.load"), "a family outside the app offers a Load button")
    check(axPress("font-studio.load", in: AXUIElementCreateApplication(getpid())), "the Load button can be pressed")
    await pause(1300)
    let during = Set(tree(window).map(\.identifier))
    snapshot(window, "font-delivery-2-loading")
    check(during.contains("font-studio.cancel"), "a load can be cancelled while it runs",
          "state \(String(describing: fonts.delivery?.state(of: "demo")))")
    for _ in 0..<20 where fonts.verified.isEmpty { await pause(300) }
    await pause(600)
    let loaded = tree(window)
    snapshot(window, "font-delivery-3-loaded")
    check(fonts.verified.map(\.sha256) == [face.sha256], "the loaded face is checked and offered")
    check(loaded.contains { $0.identifier == "font-studio.remove" }, "a loaded family can be removed")
    let unnamed = loaded.filter { controlRoles.contains($0.role) && !windowButtons.contains($0.subrole) && $0.label.isEmpty }
    check(unnamed.isEmpty, "every control beside a loaded family has an accessible name",
          unnamed.map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", "))
    fonts.add(fonts.verified[0])
    try await fonts.unload("demo")
    check(fonts.verified.isEmpty && fonts.faces.isEmpty, "removing a family withdraws its faces from the session")
}

// MARK: Scenario

Task { @MainActor in
    do {
        let fonts = FontSessionModel(studio: studio, fontRoot: fontRoot)
        let (report, reportWindow) = try open("report", fonts: fonts, at: NSPoint(x: 40, y: 80))
        let (letter, letterWindow) = try open("letter", fonts: fonts, at: NSPoint(x: 120, y: 40))
        app.activate()
        enableAccessibility()
        await pause(1200)

        // Two windows, two drafts.
        check(app.windows.filter { $0.isVisible }.count >= 2, "two windows are open")
        check(report !== letter && report.session.project == letter.session.project,
              "each window has its own session on the shared style")
        report.edit { try $0.setColor("color.pattern", mode: .dark, hex: "#335C62") }
        await pause()
        check(report.hasChanges && !letter.hasChanges, "an edit in one window leaves the other window's draft alone")
        check(report.hex("color.pattern", .dark) == "#335C62" && letter.hex("color.pattern", .dark) == "#3A6268",
              "each window previews its own draft",
              "\(report.hex("color.pattern", .dark) ?? "-") / \(letter.hex("color.pattern", .dark) ?? "-")")
        snapshot(reportWindow, "report-colors")

        // Keyboard: undo, apply for all uses, apply only here.
        await key("z", code: 6, .command, in: reportWindow)
        check(!report.hasChanges, "Command-Z undoes in the key window", report.message ?? "draft still changed")
        // A real Shift-Command-Z reports "Z" or "z" depending on the layout; try the shifted form first.
        await key("Z", code: 6, [.command, .shift], in: reportWindow)
        if !report.canUndo { await key("z", code: 6, [.command, .shift], in: reportWindow) }
        check(report.hasChanges && report.hex("color.pattern", .dark) == "#335C62" && !report.canRedo,
              "Shift-Command-Z redoes the undone edit", report.message ?? "redo did not restore the edit")
        report.edit { try $0.setColor("color.pattern", mode: .dark, hex: "#335C62") }
        await key("s", code: 1, .command, in: reportWindow)
        check(report.lastResult?.revision == 1 && !report.hasChanges, "Command-S applies to all uses",
              report.message ?? "result \(String(describing: report.lastResult))")
        letter.edit { try $0.setDimension("space.paragraph", mode: .light, value: 12) }
        await pause()
        await key("s", code: 1, .command, in: letterWindow)
        let keyName = app.keyWindow?.identifier?.rawValue ?? "none"
        check(letter.hasChanges && (letter.message ?? "").contains("Another window saved"),
              "the second window cannot overwrite the first",
              "\(letter.message ?? "no message"); key window \(keyName), can apply \(letter.canApply), active \(app.isActive)")
        await key("s", code: 1, [.command, .option], in: letterWindow)
        check(letter.lastResult?.project == "petrol-letter" && (try? library.project(for: "report")) == "petrol",
              "Option-Command-S applies only here", letter.message ?? "result \(String(describing: letter.lastResult))")
        report.edit { try $0.setColor("color.ink", mode: .light, hex: "#123456") }
        await key("\u{1b}", code: 53, in: reportWindow)
        await pause()
        let dialogShown = reportWindow.attachedSheet != nil
            || app.windows.contains { $0.isVisible && $0 !== reportWindow && $0 !== letterWindow }
        check(report.hasChanges && dialogShown, "Escape asks before discarding the window's edits",
              "changes \(report.hasChanges), dialog \(dialogShown)")
        reportWindow.attachedSheet.map { reportWindow.endSheet($0) }
        report.cancel()

        // Styles: a change for one role stays with that role and that window.
        report.edit { try $0.assignStyle("headline", to: .h2) }
        report.edit { try $0.setRoleProperty(.foreground, for: .h2, to: .value("color.pattern")) }
        await pause()
        let resolvedLight = report.preview.compiled?.resolved.light
        check(report.roles?.style(for: .h2) == "heading-2"
              && resolvedLight?.style(for: .h2).foreground?.hex == "#C6D3D5"
              && resolvedLight?.style(for: .h1).foreground?.hex == "#0B3C44",
              "a style change for Heading 2 leaves Heading 1 alone", report.message ?? "\(report.preview.diagnostics)")
        check(letter.roles?.style(for: .h2) == nil, "the other window keeps its assignments")
        report.cancel()
        check(report.roles?.style(for: .h2) == nil && !report.hasChanges, "Cancel drops the assignment")

        // Focus moves with Tab.
        report.section = .scale
        await pause()
        let before = reportWindow.firstResponder
        await key("\t", code: 48, in: reportWindow)
        await key("\t", code: 48, in: reportWindow)
        check(reportWindow.firstResponder !== before, "Tab moves the keyboard focus",
              "first responder \(String(describing: reportWindow.firstResponder))")

        // Accessibility: every control in every section has a name.
        var identifiers = Set<String>()
        var labels = Set<String>()
        for section in StyleStudioSection.allCases {
            report.section = section
            await pause(600)
            let nodes = tree(reportWindow)
            identifiers.formUnion(nodes.map(\.identifier))
            labels.formUnion(nodes.map(\.label))
            let controls = nodes.filter { controlRoles.contains($0.role) && !windowButtons.contains($0.subrole) }
            let unnamed = controls.filter { $0.label.trimmingCharacters(in: .whitespaces).isEmpty }
            check(!controls.isEmpty, "\(section.title): the accessibility tree lists controls",
                  "\(nodes.count) nodes: " + nodes.map { "\($0.role)/\($0.subrole) \($0.label)" }.joined(separator: "; "))
            check(unnamed.isEmpty, "\(section.title): every control has an accessible name",
                  unnamed.map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", "))
            snapshot(reportWindow, "report-\(section.rawValue)")
        }
        // Toolbar items bridged into NSToolbar are found by their names; identifiers inside the content.
        for name in ["All Uses", "Only Here", "Undo", "Redo", "Cancel", "Discover"] {
            check(labels.contains(name), "“\(name)” is reachable for assistive technology")
        }
        for id in ["style-studio.diagnostics", "font-studio.tab", "role.style", "role.foreground"] {
            check(identifiers.contains(id), "\(id) is reachable for assistive technology")
        }
        print("identifiers seen: " + identifiers.filter { !$0.isEmpty }.sorted().prefix(40).joined(separator: ", "))
        // One font selection for every window.
        if let face = fonts.verified.first {
            fonts.add(face)
            let inLetter = FontSelection(project: letter.sources, session: fonts.faces).entries
            check(inLetter.contains { $0.face.sha256 == face.sha256 }, "a face added in one window is offered in the other")
        } else {
            check(studio == nil, "verified catalog faces", "\(fonts.refused.count) refused")
        }
        if let fontRoot, let face = fonts.verified.first(where: { $0.faceIndex == 0 }),
           let url = FontFileRoots.checkout(fontRoot).url(of: face) {
            try await checkDelivery(face, font: Data(contentsOf: url))
        }
        if let studio {
            let counts = studio.stateCounts
            print("font catalog: \(counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")), "
                  + "\(fonts.verified.count) faces verified")
        }
        if let fontRoot {
            var seen = Set<String>()
            let files = fonts.verified.filter { ["ttf", "otf"].contains(($0.file as NSString).pathExtension) }
                .filter { seen.insert($0.sha256).inserted }.prefix(6)
                .compactMap { FontFileRoots.checkout(fontRoot).url(of: $0) }
            if !files.isEmpty { try await checkFontLibrary(Array(files)) }
        }
        try await checkPageStudio()
        try await checkStyleFile()
        try await checkPaintEditors()
    } catch {
        check(false, "scenario", "\(error)")
    }
    let failed = results.filter { !$0.0 }
    let summary = results.map(\.1).joined(separator: "\n") + "\n"
    try? Data(summary.utf8).write(to: output.appendingPathComponent("summary.txt"))
    print("\(results.count - failed.count) of \(results.count) checks passed")
    exit(failed.isEmpty ? 0 : 1)
}

// Fail rather than hang when the window server never runs the scenario.
DispatchQueue.main.asyncAfter(deadline: .now() + 300) {
    print("FAIL timeout")
    exit(1)
}
app.run()
#else
print("studio-ui-check needs macOS")
#endif
