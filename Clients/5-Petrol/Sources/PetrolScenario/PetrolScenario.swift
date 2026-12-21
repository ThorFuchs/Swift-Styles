// SPDX-License-Identifier: Apache-2.0
// The first end-to-end path of the document profile on public test data:
//
//   0-original  two documents open the same Petrol draft
//   1-edited    document A changes only heading.1, the dark ink and the paragraph space
//   2-tile      document A then swaps only the header tile
//   reopen      A is saved twice, reopened from disk without network, and compared
//   undo        every edit taken back gives the original output again
//   second      document B, never edited, still gives the original output
//
// Each step writes CSS and HTML per mode, Typst modules and samples, and a protocol of the
// resolved roles and resources. Rendering the files is a separate step (Scripts/render-petrol.sh).
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation

public struct ScenarioSummary: Sendable {
    public var lines: [String] = []
    public var failures: [String] = []
    /// Step name → style identity, text key and paint key per mode.
    public var steps: [String: [String: String]] = [:]

    mutating func check(_ name: String, _ passed: Bool, _ detail: String = "") {
        lines.append("\(passed ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
        if !passed { failures.append(name) }
    }
}

public enum PetrolScenario {
    public static let renderer = "swift-styles/petrol-client/1"

    /// The sample content every step renders.
    static let paragraphs = [
        "Petrol is a draft style for reading. Body text is _Source Sans 3_ at 16 px, which is 1 rem in CSS and 12 pt in Typst.",
        "The space after each paragraph, the ink and the header tile come from tokens, so **one edit** reaches every target.",
    ]
    static let table = [["Token", "Light", "Dark"], ["color.ink", "dark petrol", "light"], ["color.paper", "light", "dark petrol"]]

    public static func run(example: URL, output: URL, fontRoot: URL?) throws -> ScenarioSummary {
        var summary = ScenarioSummary()
        let manager = FileManager.default
        try manager.createDirectory(at: output, withIntermediateDirectories: true)
        let sourceFiles = ["petrol.resolver.json", "petrol.resources.json", "petrol.styles.json"].map {
            example.appendingPathComponent($0)
        }
        let sourceDigests = try sourceFiles.map { ResourceDigest.sha256(try Data(contentsOf: $0)) }

        // Two documents, each with its own copy of the style project.
        let projects = output.appendingPathComponent("projects")
        try? manager.removeItem(at: projects)
        let storeA = try StyleProjectStore.create(
            at: projects.appendingPathComponent("A"), resolver: sourceFiles[0], resources: sourceFiles[1], styles: sourceFiles[2])
        let storeB = try StyleProjectStore.create(
            at: projects.appendingPathComponent("B"), resolver: sourceFiles[0], resources: sourceFiles[1], styles: sourceFiles[2])

        let original = try storeA.open()
        let compiledOriginal = try original.sources.compile()
        let (availability, purpose) = try verifyFonts(compiledOriginal, fontRoot: fontRoot, output: output, summary: &summary)

        // Font Studio on the provider checkout: the catalog with its states, and only verified faces to use.
        if let root = fontRoot,
           let data = try? Data(contentsOf: root.appendingPathComponent(FontCatalogProjection.file)) {
            let studio = FontStudio(projection: try FontCatalogProjection(data: data),
                                    revision: compiledOriginal.boundFaces.first?.binding.revision ?? "")
            let counts = studio.stateCounts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }
            summary.check("font studio discovers the provider catalog", !studio.discover().isEmpty,
                          "\(studio.discover().count) families: \(counts.joined(separator: ", "))")
            let (faces, refused) = studio.verifiedFaces(fontRoot: root)
            let missing = FontSelection(document: faces).missing(in: compiledOriginal)
            summary.check("font studio offers every Petrol face with verified bytes", missing.isEmpty,
                          "\(faces.count) faces verified, \(refused.count) refused" + (missing.isEmpty ? "" : "; missing \(missing)"))
        }

        let step0 = try write(compiledOriginal, step: "0-original", output: output, availability: availability,
                              purpose: purpose, summary: &summary)

        // Only heading.1, the dark ink and the paragraph space.
        var draft = original
        try draft.setTypography("font.heading.1", "fontSize", value: .object(["value": .number(28), "unit": .string("px")]))
        try draft.setToken("color.ink", context: ("mode", "dark"), value: .object([
            "colorSpace": .string("srgb"), "components": .array([0.811765, 0.905882, 0.913725].map(JSONValue.number)),
            "alpha": .number(1), "hex": .string("#CFE7E9"),
        ]))
        try draft.setToken("space.paragraph", value: .object(["value": .number(12), "unit": .string("px")]))
        let revision1 = try storeA.save(draft)
        let edited = try storeA.open()
        let compiledEdited = try edited.sources.compile(revision: revision1)
        let step1 = try write(compiledEdited, step: "1-edited", output: output, availability: availability,
                              purpose: purpose, summary: &summary)

        // What changed: heading 1 and paragraph space in both modes, the ink only in dark.
        let h1 = (compiledOriginal.resolved.light.style(for: .h1).size, compiledEdited.resolved.light.style(for: .h1).size)
        summary.check("heading.1 24 px → 28 px", h1.0 == ThemeLength(1.5, .rem) && h1.1 == ThemeLength(1.75, .rem),
                      "\(h1.0.map { "\($0.value)\($0.unit)" } ?? "-") → \(h1.1.map { "\($0.value)\($0.unit)" } ?? "-")")
        summary.check("body unchanged",
                      compiledOriginal.resolved.light.style(for: .body) == compiledEdited.resolved.light.style(for: .body))
        summary.check("paragraph space 0.5 rem → 0.75 rem",
                      compiledEdited.resolved.light.style(for: .paragraph).layout.after == ThemeLength(0.75, .rem))
        summary.check("light ink unchanged", compiledEdited.resolved.light.ink == compiledOriginal.resolved.light.ink)
        summary.check("dark ink #F5F9F9 → #CFE7E9", compiledEdited.resolved.dark.ink.hex == "#CFE7E9")
        // The tile marks have their own token, so the ink edit leaves the paint alone.
        summary.check("ink edit leaves the tile paint alone", step1["dark.paint"] == step0["dark.paint"]
                      && step1["light.paint"] == step0["light.paint"])

        // Only the tile.
        var tileDraft = edited
        try tileDraft.setTile("surface.header", pattern: "TIL-0007")
        let revision2 = try storeA.save(tileDraft)
        let reopened = try storeA.open()
        let compiledTile = try reopened.sources.compile(revision: revision2)
        let step2 = try write(compiledTile, step: "2-tile", output: output, availability: availability,
                              purpose: purpose, summary: &summary)
        // The identity includes the revision; at the same revision the tile leaves it alone.
        let sameRevision = try tileDraft.sources.compile(revision: revision1)
        summary.check("tile swap keeps the style identity at the same revision",
                      sameRevision.resolved.styleIdentity == compiledEdited.resolved.styleIdentity)
        summary.check("tile swap changes only the paint key",
                      step2["light.paint"] != step1["light.paint"] && step2["dark.paint"] != step1["dark.paint"]
                      && step2["light.text"] != nil && compiledTile.resolved.light == compiledEdited.resolved.light)
        for (name, compiled) in [("original", compiledOriginal), ("edited", compiledEdited), ("tile swap", compiledTile)] {
            let lowest = CompiledStyleProject.tileContrast(compiled.resolved, tiles: compiled.tiles)
                .map { "\($0.mode.rawValue) \(String(format: "%.2f", $0.ratio)):1 (\($0.channel))" }
            summary.check("header text ≥ 4.5:1 on every tile channel, \(name)",
                          !compiled.diagnostics.contains { $0.code == "tile-low-contrast" }, lowest.joined(separator: ", "))
        }
        summary.check("bold and italic roles bound to their own faces",
                      [DocumentStyleRole.tableHeader, .strong, .h2].allSatisfy { role in
                          compiledOriginal.faces.first { $0.role == role }?.binding?.faceID == "source-sans-3/bold" }
                      && compiledOriginal.faces.first { $0.role == .emphasis }?.binding?.faceID == "source-sans-3/italic"
                      && !compiledOriginal.diagnostics.contains { $0.code == "face-weight-missing" })
        summary.check("tile is TIL-0007 stripes.diagonal",
                      compiledTile.tiles.first.map { "\($0.pattern.id) \($0.pattern.key)" } == "TIL-0007 stripes.diagonal")

        // Reopen offline: the saved files give the same output.
        let again = try StyleProjectStore(directory: projects.appendingPathComponent("A")).open()
        let againCSS = try again.sources.compile(revision: revision2).css(mode: .dark).source
        summary.check("reopened project gives the saved output",
                      againCSS == (try compiledTile.css(mode: .dark).source) && again.baseRevision == 2)

        // A stale draft cannot overwrite a newer save.
        do {
            _ = try storeA.save(edited)
            summary.check("stale save refused", false)
        } catch StyleProjectError.revisionConflict(let expected, let found) {
            summary.check("stale save refused", expected == 1 && found == 2, "draft at \(expected), stored \(found)")
        }

        // Surface Studio: a rotated placement imported from a Rhoe offset. Paint moves the phase along
        // the page axes, so the import folds it into the origin; the file stores Paint's convention.
        var surfaceDraft = try storeA.open()
        let placement = try TilePlacement.fromRhoe(
            anchorX: 0, anchorY: 0, phaseX: 0.25, phaseY: 0, cellWidth: 12, cellHeight: 12, rotation: 23)
        try surfaceDraft.setTilePlacement("surface.header", placement)
        let revision3 = try storeA.save(surfaceDraft)
        let compiledSurface = try storeA.open().sources.compile(revision: revision3)
        let step3 = try write(compiledSurface, step: "3-surface", output: output, availability: availability,
                              purpose: purpose, summary: &summary)
        let surfaceUse = compiledSurface.tiles.first
        summary.check("rhoe offset becomes a Paint origin with phase zero",
                      surfaceUse.map { $0.paint.phaseX == nil && $0.paint.rotation == 23 } == true,
                      String(format: "anchor %.4f, %.4f", placement.anchorX, placement.anchorY))
        summary.check("placement changes only the paint key",
                      step3["light.paint"] != step2["light.paint"] && compiledSurface.resolved.light == compiledTile.resolved.light)
        let surfaceCSS = try compiledSurface.css(mode: .light)
        let surfaceTypst = try compiledSurface.typst(availableFamilies: [])
        summary.check("css draws the rotation, typst takes the allowed fallback",
                      !surfaceCSS.diagnostics.contains { $0.code.hasPrefix("tile-") }
                      && surfaceCSS.source.contains("rotate(23)")
                      && surfaceTypst.style.diagnostics.contains { $0.code == "tile-fallback-used" }
                      && !surfaceTypst.style.source.contains("header-row: tiling"))
        let studio = try SurfaceStudio()
        summary.check("surface studio lists 14 families and 58 patterns",
                      studio.families.count == 14 && studio.families.reduce(0) { $0 + $1.patterns.count } == 58)

        // Undo every edit: the original output again.
        var undo = draft
        try undo.setTile("surface.header", pattern: "TIL-0007")
        var undoSteps = 0
        while undo.canUndo {
            try undo.undo()
            undoSteps += 1
        }
        let undone = try undo.sources.compile()
        let undoDiff = try differences(undone, compiledOriginal)
            + (undo.sources == original.sources ? [] : ["sources"])
        summary.check("undo restores the original", undoDiff.isEmpty,
                      "\(undoSteps) edits taken back" + (undoDiff.isEmpty ? "" : "; differs: " + undoDiff.joined(separator: "; ")))

        // Document B was never edited.
        let second = try storeB.open().sources.compile()
        let secondRevision = try storeB.revision()
        let secondDiff = try differences(second, compiledOriginal) + (secondRevision == 0 ? [] : ["revision \(secondRevision)"])
        summary.check("second document unchanged", secondDiff.isEmpty, secondDiff.joined(separator: "; "))

        // The example files were read, never written.
        let after = try sourceFiles.map { ResourceDigest.sha256(try Data(contentsOf: $0)) }
        summary.check("source files unchanged", after == sourceDigests)

        summary.steps = ["0-original": step0, "1-edited": step1, "2-tile": step2, "3-surface": step3]
        let report: [String: Any] = [
            "renderer": renderer, "purpose": purpose.rawValue, "steps": summary.steps,
            "checks": summary.lines, "failures": summary.failures,
        ]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: output.appendingPathComponent("summary.json"))
        return summary
    }

    /// Hashes the bound font files in a provider checkout. Only matching bytes count as available;
    /// a family name alone never does.
    static func verifyFonts(_ compiled: CompiledStyleProject, fontRoot: URL?, output: URL, summary: inout ScenarioSummary)
        throws -> (FontAvailabilitySnapshot, ResourceEvidencePurpose)
    {
        var faces: [FontFaceIdentity] = []
        let fontsOut = output.appendingPathComponent("fonts")
        for (_, binding) in compiled.boundFaces {
            guard let root = fontRoot else { continue }
            let file = root.appendingPathComponent(binding.file)
            guard let data = try? Data(contentsOf: file) else {
                summary.check("font file \(binding.faceID) present", false, file.path)
                continue
            }
            let digest = ResourceDigest.sha256(data)
            summary.check("font file \(binding.faceID) digest", digest == binding.sha256, String(digest.prefix(16)))
            guard digest == binding.sha256 else { continue }
            try FileManager.default.createDirectory(at: fontsOut, withIntermediateDirectories: true)
            try data.write(to: fontsOut.appendingPathComponent(file.lastPathComponent))
            faces.append(FontFaceIdentity(
                origin: .catalog, familyID: binding.familyID, familyName: binding.familyName,
                faceID: binding.faceID, sha256: digest, faceIndex: binding.faceIndex))
        }
        let availability = FontAvailabilitySnapshot(catalogRevision: fontRoot == nil ? "" : "provider-checkout", faces: faces)
        return (availability, faces.isEmpty ? .preview : .strictExport)
    }

    /// Writes all targets of one step and returns its keys.
    static func write(_ compiled: CompiledStyleProject, step: String, output: URL, availability: FontAvailabilitySnapshot,
                      purpose: ResourceEvidencePurpose, summary: inout ScenarioSummary) throws -> [String: String] {
        let dir = output.appendingPathComponent(step)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func save(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }

        var keys: [String: String] = ["styleIdentity": compiled.resolved.styleIdentity]
        var diagnostics = compiled.diagnostics
        for mode in ThemeMode.allCases {
            let name = mode == .light ? "light" : "dark"
            let css = try compiled.css(mode: mode, fontBaseURL: "../fonts")
            diagnostics += css.diagnostics
            try save("\(name).css", css.source)
            try save("\(name).html", html(cssFile: "\(name).css"))
            try save("sample-\(name).typ", typstSample(mode: name))
            let key = compiled.outputKey(mode: mode, renderer: renderer, availability: availability, purpose: purpose)
            keys["\(name).text"] = key.text
            keys["\(name).paint"] = key.paint
            keys["\(name).output"] = key.output
        }
        let typst = try compiled.typst(availableFamilies: Set(availability.faces.map(\.familyName)))
        diagnostics += typst.theme.diagnostics + typst.style.diagnostics
        try save("theme.typ", typst.theme.source)
        try save("style.typ", typst.style.source)
        try compiled.protocolJSON(availability: availability, purpose: purpose, renderer: renderer)
            .write(to: dir.appendingPathComponent("protocol.json"))
        try save("diagnostics.txt", diagnostics.map(\.description).joined(separator: "\n") + "\n")
        try writeNative(compiled, dir: dir, output: output, availability: availability)

        // The way back to a plain DocumentStyles theme, with what it cannot hold.
        let legacy = try compiled.legacyThemeExport()
        try legacy.data.write(to: dir.appendingPathComponent("legacy-theme.json"))
        try save("legacy-lost.txt", legacy.lost.joined(separator: "\n") + "\n")
        summary.check("\(step) legacy theme keeps the style identity",
                      try ResolvedTheme(StyleTheme.decode(legacy.data)).styleIdentity == compiled.resolved.styleIdentity,
                      "\(legacy.lost.count) properties listed as lost")

        // A strict export stops before writing when a required face, the paint identity, a refused tile
        // fallback or an unverified Typst family name is not settled.
        let targetFindings = compiled.exportFindings(target: "css") + compiled.exportFindings(target: "typst")
        keys["paint.strict"] = targetFindings.isEmpty ? "allowed" : "refused"
        for mode in ThemeMode.allCases {
            let evidence = ResourceEvidence(
                theme: compiled.resolved, mode: mode, profileVersion: compiled.profile, rendererVersion: renderer,
                requests: compiled.fontRequests(mode: mode), availability: availability, purpose: .strictExport)
            let verified = (try? evidence.requireStrictExport()) != nil
            keys["\(mode == .light ? "light" : "dark").strict"] = verified && targetFindings.isEmpty ? "allowed" : "refused"
        }
        summary.lines.append("STEP \(step) style \(compiled.resolved.styleIdentity.prefix(12)) strict=\(keys["light.strict"]!)")
        return keys
    }

    /// Native text on Apple platforms: Core Text lays out the heading and paragraphs with the verified
    /// font files. Skipped without verified faces or without Core Text.
    static func writeNative(_ compiled: CompiledStyleProject, dir: URL, output: URL, availability: FontAvailabilitySnapshot) throws {
        #if canImport(CoreText) && canImport(ImageIO)
        guard !availability.faces.isEmpty else { return }
        var files: [String: URL] = [:]
        for (_, binding) in compiled.boundFaces {
            files[binding.faceID] = output.appendingPathComponent("fonts").appendingPathComponent(
                URL(fileURLWithPath: binding.file).lastPathComponent)
        }
        let blocks: [(role: DocumentStyleRole, text: String)] = [(.h1, "Petrol draft")] + paragraphs.map { (.paragraph, $0) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        for mode in ThemeMode.allCases {
            let layout = try compiled.nativeText(mode: mode, blocks: blocks, fontFiles: files)
            try layout.png().write(to: dir.appendingPathComponent("native-\(mode.rawValue.lowercased()).png"))
            try encoder.encode(layout.report).write(to: dir.appendingPathComponent("native-\(mode.rawValue.lowercased()).json"))
        }
        #endif
    }

    /// The sample marks strong text as `**…**` and emphasis as `_…_`; each target writes its own markup.
    static func markup(_ text: String, strong: (String, String), emphasis: (String, String)) -> String {
        func spans(_ text: String, _ marker: String, _ tags: (String, String), inner: (String) -> String) -> String {
            text.components(separatedBy: marker).enumerated().map { index, part in
                index % 2 == 1 ? tags.0 + inner(part) + tags.1 : inner(part)
            }.joined()
        }
        return spans(text, "**", strong) { spans($0, "_", emphasis) { $0 } }
    }

    /// What differs between two compiled projects: the style identity and, per mode, the first
    /// differing CSS line. Empty when both give the same output.
    static func differences(_ a: CompiledStyleProject, _ b: CompiledStyleProject) throws -> [String] {
        var result: [String] = []
        if a.resolved.styleIdentity != b.resolved.styleIdentity {
            result.append("style \(a.resolved.styleIdentity.prefix(12)) vs \(b.resolved.styleIdentity.prefix(12))")
            if a.resolved.light != b.resolved.light { result.append("light roles") }
            if a.resolved.dark != b.resolved.dark { result.append("dark roles") }
        }
        for mode in ThemeMode.allCases {
            let x = try a.css(mode: mode).source.split(separator: "\n"), y = try b.css(mode: mode).source.split(separator: "\n")
            if let line = (0..<min(x.count, y.count)).first(where: { x[$0] != y[$0] }) ?? (x.count == y.count ? nil : min(x.count, y.count)) {
                let left = line < x.count ? String(x[line].prefix(160)) : "-", right = line < y.count ? String(y[line].prefix(160)) : "-"
                result.append("\(mode.rawValue) css line \(line + 1): \(left) | \(right)")
            }
        }
        return result
    }

    static func html(cssFile: String) -> String {
        let rows = table.enumerated().map { index, row in
            let cells = row.map { index == 0 ? "<th>\($0)</th>" : "<td>\($0)</td>" }.joined()
            return index == 0 ? "<thead><tr>\(cells)</tr></thead><tbody>" : "<tr>\(cells)</tr>"
        }.joined() + "</tbody>"
        return """
            <!doctype html>
            <html><head><meta charset="utf-8"><link rel="stylesheet" href="\(cssFile)"></head>
            <body><main>
            <h1>Petrol draft</h1>
            \(paragraphs.map { "<p>\(markup($0, strong: ("<strong>", "</strong>"), emphasis: ("<em>", "</em>")))</p>" }.joined(separator: "\n"))
            <table>\(rows)</table>
            </main></body></html>

            """
    }

    static func typstSample(mode: String) -> String {
        let cells = table.flatMap { $0 }.map { "[\($0)]" }.joined(separator: ", ")
        return """
            #import "style.typ": document-style
            #set page(width: 14cm, height: auto, margin: 1cm)
            #show: document-style.with(mode: "\(mode)")

            = Petrol draft

            \(paragraphs.map { markup($0, strong: ("*", "*"), emphasis: ("_", "_")) }.joined(separator: "\n\n"))

            #table(columns: 3, \(cells))

            """
    }
}
