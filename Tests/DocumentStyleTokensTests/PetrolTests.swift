// SPDX-License-Identifier: Apache-2.0
// The Petrol document profile on public test data: DTCG source → bindings → styles → roles →
// CSS, Typst and protocol, plus edits, save, reopen and undo.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Paint
import Testing

private func styles(_ edit: (inout JSONValue) throws -> Void) throws -> StyleProjectSources {
    var sources = try Petrol.sources()
    try edit(&sources.styles)
    return sources
}

private func failures(_ sources: StyleProjectSources) -> [String] {
    do {
        _ = try sources.compile()
        return []
    } catch StyleCompileError.failed(let diagnostics) {
        return diagnostics.filter { $0.severity == .error }.map(\.code)
    } catch {
        return ["\(error)"]
    }
}

@Test func petrolResolvesRolesUnitsAndResources() throws {
    let compiled = try Petrol.compile()
    let light = compiled.resolved.light, dark = compiled.resolved.dark
    #expect(light.style(for: .body).size == ThemeLength(1, .rem))
    #expect(light.style(for: .body).size?.points == 12)
    #expect(light.style(for: .body).layout.leading == 1.5)
    #expect(light.style(for: .body).font == ResolvedFont(family: "Source Sans 3", generic: .sansSerif))
    #expect(light.style(for: .h1).size == ThemeLength(1.5, .rem))
    #expect(light.style(for: .paragraph).layout.after == ThemeLength(0.5, .rem))
    // Paper and ink swap between the modes.
    #expect(light.paper.hex == "#F5F9F9" && light.ink.hex == "#0B3C44")
    #expect(dark.paper.hex == "#0B3C44" && dark.ink.hex == "#F5F9F9")
    #expect(compiled.roles.first { $0.role == "paragraph" }?.chain == ["prose", "reading"])
    #expect(compiled.roles.first { $0.role == "paragraph" }?.properties["typography"]
        == RolePropertySource(style: "reading", source: "font.body"))

    let font = try #require(compiled.fonts.first { $0.role == .body })
    #expect(font.selector == "sans.source" && font.binding.faceID == "source-sans-3/regular" && font.binding.faceIndex == 0)
    let tile = try #require(compiled.tiles.first)
    #expect(tile.role == .tableHeaderRow && tile.pattern.id == "TIL-0001" && tile.pattern.key == "dots.fine")
    #expect(try tile.fills[.light]!.colors[.background]!.hex().uppercased() == "#F5F9F9")
    #expect(try tile.fills[.dark]!.colors[.primary]!.hex().uppercased() == "#3A6268")
    #expect(try tile.fills[.light]!.colors[.primary]!.hex().uppercased() == "#C6D3D5")
    // Header text and pattern foreground are separate colors; every channel keeps 4.5:1 against the text.
    #expect(!compiled.diagnostics.contains { $0.code == "tile-low-contrast" || $0.code == "face-weight-missing" })
    #expect(CompiledStyleProject.tileContrast(compiled.resolved, tiles: compiled.tiles).allSatisfy { $0.ratio >= 4.5 })
    // 700 roles use the Bold file, 400 roles the Regular file, never one face for both.
    #expect(compiled.faces.first { $0.role == .strong }?.binding?.faceID == "source-sans-3/bold")
    #expect(compiled.faces.first { $0.role == .tableHeader }?.binding?.faceID == "source-sans-3/bold")
    #expect(compiled.faces.first { $0.role == .paragraph }?.binding?.faceID == "source-sans-3/regular")
    #expect(tile.fills[.light]!.cellWidth == 12)
    #expect(compiled.resolved.light.style(for: .tableHeaderRow).surface == .solid(ThemeColorValue(hex: "#F5F9F9")!))
    #expect(try Petrol.compile().resolved.styleIdentity == compiled.resolved.styleIdentity)
}

@Test func targetsConvertUnitsOnceAndCarryResources() throws {
    let compiled = try Petrol.compile()
    let css = try compiled.css(mode: .dark).source
    #expect(css.contains("@font-face { font-family: 'Source Sans 3'; src: url('fonts/SourceSans3-Regular.otf')"))
    #expect(css.contains("main p { font-family: 'Source Sans 3', sans-serif; font-size: 1rem;"))
    #expect(css.contains("margin-block-end: 0.5rem;"))
    #expect(css.contains("main thead tr { background-image: url(\"data:image/svg+xml,") && css.contains("background-size: 12px 12px;"))
    let typst = try compiled.typst(availableFamilies: ["Source Sans 3"])
    #expect(typst.theme.source.contains("set text(font: (\"Source Sans 3\", \"Libertinus Serif\"), size: 12pt"))
    #expect(typst.style.source.contains("tiling(size: (9pt, 9pt), relative: \"parent\")"))
    #expect(typst.theme.source.contains("set par(leading: 0.8em, spacing: 0.8em + 6pt)"))
    #expect(typst.style.source.contains("show table: set block(above: 0.8em + 6pt)"))
    // Both targets draw one 0.5 pt rule below each row, in the table rule color.
    #expect(css.contains("main th, main td { border: 0; border-bottom: 0.5pt solid var(--theme-rule); }"))
    #expect(typst.style.source.contains(
        "set table(stroke: (x, y) => (bottom: 0.5pt + (light: rgb(\"#0B3C44\"), dark: rgb(\"#F5F9F9\")).at(mode)))"))
    #expect(compiled.tableRuleColor(mode: .dark) == "#F5F9F9")

    // 18 px → 1.125 rem → 13.5 pt.
    var sources = try Petrol.sources()
    var draft = StyleProjectDraft(sources: sources)
    try draft.setTypography("font.body", "fontSize", value: .object(["value": .number(18), "unit": .string("px")]))
    sources = draft.sources
    let larger = try sources.compile()
    #expect(larger.resolved.light.style(for: .body).size == ThemeLength(1.125, .rem))
    #expect(larger.fontRequests(mode: .light).first { $0.use == "body" }?.size == 13.5)
    let record = try JSONValue(data: larger.protocolJSON(availability: .init(faces: []), purpose: .preview))
    let body = record["modes"]?["light"]?["roles"]?.arrayValue?.first { $0["role"]?.stringValue == "body" }
    #expect(body?["values"]?["size"]?["typst"]?.stringValue == "13.5pt")
    #expect(body?["values"]?["size"]?["css"]?.stringValue == "1.125rem")
}

@Test func resolverProfileIsExplicit() throws {
    #expect(try DTCGResolver(data: Data(contentsOf: Petrol.resolverURL)).profile() == .resolver2025_10)
    #expect(try DTCGResolver.candidate().profile() == .legacyUnversioned)
    #expect(throws: DesignTokenError.self) { try DTCGResolver.candidate().resolveStrict(context: ["theme": "midnight"]) }
    #expect(throws: DesignTokenError.unsupported("resolver version 2026.1")) {
        _ = try DTCGResolver(document: .object(["version": .string("2026.1")])).profile()
    }
    // Descriptions and extensions are kept in the source and ignored by resolution.
    let document = ##"{"version": "2025.10", "sets": {"s": {"sources": [{"a": {"$description": "x", "$extensions": {"org.example": 1}, "$type": "number", "$value": 2}}]}}, "resolutionOrder": [{"$ref": "#/sets/s"}]}"##
    #expect(try DTCGResolver(data: Data(document.utf8)).resolveStrict()["a"] == .number(2))
    let unknown = ##"{"version": "2025.10", "sets": {"s": {"sources": [{"a": {"$private": 1, "$type": "number", "$value": 2}}]}}, "resolutionOrder": [{"$ref": "#/sets/s"}]}"##
    #expect(throws: DesignTokenError.self) { try DTCGResolver(data: Data(unknown.utf8)).resolveStrict() }
}

@Test func missingInheritsNullRemovesAndZeroIsAValue() throws {
    // prose sets foreground to null: the paragraph keeps no color of its own.
    let removed = try styles { try $0.set(["styles", "prose"], to: .object([
        "inherits": .string("reading"), "spaceAfter": .string("space.paragraph"), "foreground": .null])) }
    let compiled = try removed.compile()
    #expect(compiled.theme.style(for: .paragraph)?.foregroundRef == nil)
    #expect(compiled.theme.style(for: .paragraph)?.fontRef == "font/sans")
    #expect(compiled.roles.first { $0.role == "paragraph" }?.properties["foreground"] == nil)

    // A 0 px token is a value: the space is there and zero.
    var zero = StyleProjectDraft(sources: try Petrol.sources())
    try zero.setToken("space.paragraph", value: .object(["value": .number(0), "unit": .string("px")]))
    // Scale steps must be positive in DocumentStyles, so the theme binds zero without one.
    #expect(try zero.sources.compile().theme.style(for: .paragraph)?.layout?.after == .zero)
}

@Test func impermissibleAssignmentStaysDiagnosable() throws {
    let sources = try styles { try $0.set(["assignments", "table.header-row"], to: .string("reading")) }
    let compiled = try sources.compile()
    let codes = compiled.diagnostics.filter { $0.subject == "table.header-row" }.map(\.code)
    #expect(codes == ["property-not-allowed", "property-not-allowed", "property-not-allowed"])
    #expect(compiled.theme.style(for: .tableHeaderRow)?.fontRef == nil)
}

@Test func modesConflictsAndBindingsAreChecked() throws {
    // A size that differs between light and dark cannot be held by one theme value.
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    var dark = draft.sources.resolver["modifiers"]!["mode"]!["contexts"]!["dark"]!.arrayValue!
    var first = dark[0]
    try first.set(["space"], to: .object(["paragraph": .object(["$type": .string("dimension"),
        "$value": .object(["value": .number(10), "unit": .string("px")])])]))
    dark[0] = first
    var resolver = draft.sources.resolver
    try resolver.set(["modifiers", "mode", "contexts", "dark"], to: .array(dark))
    #expect(failures(StyleProjectSources(resolver: resolver, resources: draft.sources.resources,
                                         styles: draft.sources.styles)) == ["mode-dependent-value"])

    // The token's family must name the bound face.
    try draft.setTypography("font.body", "fontFamily", value: .string("Source Serif 4"))
    #expect(failures(draft.sources) == ["family-mismatch", "family-mismatch"])  // body and paragraph

    // A selector without a binding binds no file.
    let unbound = try styles { try $0.set(["styles", "reading", "font"], to: .string("serif.literata")) }
    #expect(failures(unbound).contains("font-binding-missing"))

    // Resource IDs are named, never derived.
    let unnamed = try styles { try $0.set(["resourceNames"], to: .object([:])) }
    #expect(failures(unnamed).allSatisfy { $0 == "resource-unnamed" })

    // A resolver without light/dark cannot be a document profile.
    var noMode = try Petrol.sources()
    try noMode.resolver.set(["modifiers"], to: .object([:]))
    #expect(throws: StyleCompileError.self) { try noMode.compile() }
}

@Test func familyNameAloneProvesNoFace() throws {
    let compiled = try Petrol.compile()
    let requests = compiled.fontRequests(mode: .light)
    // A face with the same family name but other bytes is not the bound face.
    var lookalike = Petrol.verifiedFace
    lookalike.sha256 = String(repeating: "c", count: 64)
    let evidence = ResourceEvidence(
        theme: compiled.resolved, mode: .light, profileVersion: "document/1", rendererVersion: "test",
        requests: requests, availability: .init(faces: [lookalike]), purpose: .strictExport)
    #expect(throws: ResourceEvidenceError.self) { try evidence.requireStrictExport() }
    let exact = ResourceEvidence(
        theme: compiled.resolved, mode: .light, profileVersion: "document/1", rendererVersion: "test",
        requests: requests, availability: .init(faces: [lookalike] + Petrol.verifiedFaces), purpose: .strictExport)
    try exact.requireStrictExport()
}

@Test func missingBoldIsDiagnosedAndRefusedForStrictExport() throws {
    // Without the Bold binding the 700 roles have no face: a warning in the project, and strict export refuses.
    var sources = try Petrol.sources()
    try sources.resources.set(["fonts", "sans.source", "alternates"], to: .array([.string("sans.source.italic")]))
    let compiled = try sources.compile()
    let missing = compiled.diagnostics.filter { $0.code == "face-weight-missing" }
    #expect(missing.count == 1 && missing[0].severity == .warning)
    #expect(missing[0].detail.contains("strong") && missing[0].detail.contains("table.header-cell"))
    let evidence = ResourceEvidence(
        theme: compiled.resolved, mode: .light, profileVersion: "document/1", rendererVersion: "test",
        requests: compiled.fontRequests(mode: .light), availability: .init(faces: Petrol.verifiedFaces),
        purpose: .strictExport)
    do {
        try evidence.requireStrictExport()
        Issue.record("strict export accepted a missing Bold face")
    } catch ResourceEvidenceError.strictExportRefused(let uses) {
        #expect(uses["strong"] == "missing" && uses["table.header-cell"] == "missing")
        #expect(uses["paragraph"] == nil && uses["emphasis"] == nil)
    }
}

@Test func tilesUseTheCatalogAndReportGaps() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTile("surface.header", pattern: "stripes.pinstripe")  // needs a secondary channel
    #expect(failures(draft.sources) == ["tile-channel-missing"])
    try draft.undo()
    try draft.sources.compile()

    var stale = try Petrol.sources()
    try stale.resources.set(["paints", "surface.header", "catalogDigest"], to: .string("0000"))
    #expect(try stale.compile().diagnostics.contains { $0.code == "catalog-changed" })

    var rotated = try Petrol.sources()
    try rotated.resources.set(["paints", "surface.header"], to: rotated.resources["paints"]!["surface.header"]!)
    var paint = rotated.resources["paints"]!["surface.header"]!.objectValue!
    paint["rotation"] = .number(23)
    try rotated.resources.set(["paints", "surface.header"], to: .object(paint))
    let compiled = try rotated.compile()
    // CSS draws the rotation; Typst tilings are axis-aligned, so Typst takes the allowed fallback.
    #expect(try !compiled.css(mode: .light).diagnostics.contains { $0.code.hasPrefix("tile-") })
    #expect(try compiled.typst(availableFamilies: []).style.diagnostics.contains { $0.code == "tile-fallback-used" })
    #expect(TileCatalogDigest.digest(try TileCatalog.bundled()) == compiled.tiles[0].paint.catalogDigest)
}

@Test func inkOnThePatternIsANegativeFixture() throws {
    // The earlier binding used the text ink as the pattern foreground: text and dots become the same color.
    var sources = try Petrol.sources()
    try sources.resources.set(["paints", "surface.header", "channels", "primary"], to: .string("color.ink"))
    let compiled = try sources.compile()
    let low = compiled.diagnostics.filter { $0.code == "tile-low-contrast" }
    #expect(Set(low.map { String($0.detail.prefix { $0 != ":" }) }) == ["Light", "Dark"])
    let worst = CompiledStyleProject.tileContrast(compiled.resolved, tiles: compiled.tiles).map(\.ratio).min()!
    #expect(worst < 1.01)

    // With the pattern color, the lowest ratio holds after a dark-ink edit and after a tile swap.
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setToken("color.ink", context: ("mode", "dark"), value: .object([
        "colorSpace": .string("srgb"), "components": .array([0.811765, 0.905882, 0.913725].map(JSONValue.number)),
        "alpha": .number(1)]))
    try draft.setTile("surface.header", pattern: "TIL-0007")
    let edited = try draft.sources.compile()
    #expect(!edited.diagnostics.contains { $0.code == "tile-low-contrast" })
    #expect(CompiledStyleProject.tileContrast(edited.resolved, tiles: edited.tiles).allSatisfy { $0.ratio >= 4.5 })
}

@Test func outputKeysSeparateTextAndPaint() throws {
    let availability = FontAvailabilitySnapshot(faces: Petrol.verifiedFaces)
    let original = try Petrol.compile()
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    try draft.setTile("surface.header", pattern: "TIL-0007")
    let swapped = try draft.sources.compile()
    for mode in ThemeMode.allCases {
        let a = original.outputKey(mode: mode, renderer: "r", availability: availability, purpose: .strictExport)
        let b = swapped.outputKey(mode: mode, renderer: "r", availability: availability, purpose: .strictExport)
        #expect(a.text == b.text && a.paint != b.paint && a.output != b.output)
    }
    // A face nobody uses does not change a key; the bound face's bytes do.
    let extra = FontFaceIdentity(origin: .catalog, familyID: "other", familyName: "Other", faceID: "other/regular",
                                 sha256: String(repeating: "d", count: 64))
    let base = original.outputKey(mode: .light, renderer: "r", availability: availability, purpose: .strictExport)
    #expect(original.outputKey(mode: .light, renderer: "r", availability: .init(faces: Petrol.verifiedFaces + [extra]),
                               purpose: .strictExport).text == base.text)
    #expect(original.outputKey(mode: .light, renderer: "r", availability: .init(faces: []), purpose: .strictExport).text
        != base.text)
}

@Test func editsSaveReopenAndUndoWithoutLoss() throws {
    let folder = try Petrol.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try StyleProjectStore.create(
        at: folder.appendingPathComponent("A"), resolver: Petrol.resolverURL, resources: Petrol.resourcesURL,
        styles: Petrol.stylesURL)
    var draft = try store.open()
    try draft.setToken("color.ink", context: ("mode", "dark"), value: .object([
        "colorSpace": .string("srgb"), "components": .array([0.811765, 0.905882, 0.913725].map(JSONValue.number)),
        "alpha": .number(1)]))
    // Fields the model does not know survive the save.
    var styles = draft.sources.styles
    try styles.set(["styles", "reading"], to: .object(
        (styles["styles"]!["reading"]!.objectValue ?? [:]).merging(["x-note": .string("kept")]) { a, _ in a }))
    draft = StyleProjectDraft(sources: StyleProjectSources(resolver: draft.sources.resolver, resources: draft.sources.resources,
                                                           styles: styles), baseRevision: draft.baseRevision)
    #expect(try store.save(draft) == 1)
    let reopened = try store.open()
    #expect(reopened.baseRevision == 1)
    #expect(reopened.sources.styles["styles"]?["reading"]?["x-note"] == .string("kept"))
    #expect(reopened.sources.resolver["sets"]?["base"]?["sources"]?.arrayValue?[0]["font"]?["body"]?["$description"]
        == .string("Reading text."))
    #expect(try reopened.sources.compile().resolved.dark.ink.hex == "#CFE7E9")
    #expect(try reopened.sources.compile().resolved.light.ink.hex == "#0B3C44")

    // A draft from before the save cannot overwrite it.
    #expect(throws: StyleProjectError.revisionConflict(expected: 0, found: 1)) { try store.save(StyleProjectDraft(
        sources: try Petrol.sources(), baseRevision: 0)) }
    // A draft that does not compile leaves the stored project alone.
    var broken = reopened
    try broken.setTile("surface.header", pattern: "TIL-0008")
    #expect(throws: StyleCompileError.self) { try store.save(broken) }
    #expect(try store.revision() == 1)

    // Undo goes back step by step.
    var undo = reopened
    try undo.setToken("space.paragraph", value: .object(["value": .number(12), "unit": .string("px")]))
    try undo.undo()
    #expect(undo.sources == reopened.sources)
    #expect(throws: StyleProjectError.nothingToUndo) { try undo.undo() }

    // A changed file is detected on open.
    try Data("{}".utf8).write(to: folder.appendingPathComponent("A/styles.json"))
    #expect(throws: StyleProjectError.damaged("styles.json")) { try store.open() }
}

@Test func paintIdentityHasFileAndGeometryDigests() throws {
    // The catalog file and the geometry are both checked; a strict export needs both.
    let file = "ac2f0f4fd2f84f6da248999843e068bd4d98baf0b527d2f5f0e09a493b5be9c1"
    let sources = try Petrol.sources()
    let exact = try sources.compile(catalogFileSHA256: file)
    #expect(exact.tiles[0].catalogFile == "exact" && exact.tiles[0].geometryMatches)
    #expect(exact.exportFindings(target: "css").isEmpty && exact.exportFindings(target: "typst").isEmpty)
    // The program ships the catalog next to it; when found, it is the bound file.
    if let shipped = PaintCatalogFile.bundledSHA256() { #expect(shipped == file) }

    let other = try sources.compile(catalogFileSHA256: String(repeating: "0", count: 64))
    #expect(other.tiles[0].catalogFile == "changed")
    #expect(other.diagnostics.contains { $0.code == "catalog-file-changed" })
    #expect(other.exportFindings(target: "css").map(\.code) == ["paint-identity-unverified"])
    #expect(try other.css(mode: .light).source.contains("PREVIEW, not a strict export: paint-identity-unverified"))
    let missing = try sources.compile(catalogFileSHA256: nil)
    #expect(missing.tiles[0].catalogFile == "unverifiable")
    #expect(missing.exportFindings(target: "typst").map(\.code) == ["paint-identity-unverified"])
    // A reformatted file changes provenance but not the geometry or the paint key.
    let availability = FontAvailabilitySnapshot(faces: Petrol.verifiedFaces)
    #expect(other.outputKey(mode: .light, renderer: "r", availability: availability, purpose: .preview).paint
        == exact.outputKey(mode: .light, renderer: "r", availability: availability, purpose: .preview).paint)
}

@Test func fallbackIsExplicitAndAllowedByTheProfile() throws {
    let file = "ac2f0f4fd2f84f6da248999843e068bd4d98baf0b527d2f5f0e09a493b5be9c1"
    // Code blocks get the header band: CSS draws the tile on `pre`, this Typst profile cannot.
    let code = DocumentStyleRole.code.rawValue
    var sources = try Petrol.sources()
    try sources.styles.set(["assignments", code], to: .string("headerBand"))
    let allowed = try sources.compile(catalogFileSHA256: file)
    #expect(allowed.exportFindings(target: "css").isEmpty && allowed.exportFindings(target: "typst").isEmpty)
    #expect(try allowed.typst(availableFamilies: ["Source Sans 3"]).style.diagnostics
        .contains { $0.code == "tile-fallback-used" && $0.subject == code })
    #expect(allowed.resolved.dark.style(for: .code).surface == .solid(ThemeColorValue(hex: "#0B3C44")!))

    func findings(_ edit: (inout StyleProjectSources) throws -> Void) throws -> [String] {
        var changed = sources
        try edit(&changed)
        return try changed.compile(catalogFileSHA256: file).exportFindings(target: "typst").map(\.code)
    }
    #expect(try findings { try $0.styles.set(["targets", "paintFallback"], to: .null) } == ["tile-fallback-not-allowed"])
    #expect(try findings {
        var paint = $0.resources["paints"]!["surface.header"]!.objectValue!
        paint["fallback"] = nil
        try $0.resources.set(["paints", "surface.header"], to: .object(paint))
    } == ["tile-fallback-missing"])
    #expect(try findings { try $0.resources.set(["paints", "surface.header", "required"], to: .bool(true)) }
        == ["tile-required-unsupported"])
    // The CSS output is a strict export; the Typst output is labelled a preview when the fallback is refused.
    var forbidden = sources
    try forbidden.styles.set(["targets", "paintFallback"], to: .null)
    let refused = try forbidden.compile(catalogFileSHA256: file)
    #expect(try refused.typst(availableFamilies: []).style.source.contains("// PREVIEW, not a strict export: tile-fallback-not-allowed"))
    #expect(try !refused.css(mode: .light).source.contains("PREVIEW"))
}

@Test func weightsOutsideRegularAndBoldAreUnverifiedForTypst() throws {
    // Typst selects by nameID 1, which differs from the family name for Light or Semibold.
    var sources = try Petrol.sources()
    try sources.resources.set(["fonts", "sans.source.bold", "weight"], to: .number(600))
    try sources.resolver.set(["sets", "base", "sources"], to: sources.resolver["sets"]!["base"]!["sources"]!)
    let compiled = try sources.compile(catalogFileSHA256: "ac2f0f4fd2f84f6da248999843e068bd4d98baf0b527d2f5f0e09a493b5be9c1")
    #expect(compiled.exportFindings(target: "typst").map(\.code).contains("typst-family-name-unverified"))
    #expect(!compiled.exportFindings(target: "css").map(\.code).contains("typst-family-name-unverified"))
}

@Test func legacyExportKeepsRolesAndListsWhatIsLost() throws {
    let compiled = try Petrol.compile()
    let before = try Petrol.sources()
    let export = try compiled.legacyThemeExport()
    // The plain theme resolves to the same roles and identity.
    let theme = try StyleTheme.decode(export.data)
    #expect(try ResolvedTheme(theme).styleIdentity == compiled.resolved.styleIdentity)
    #expect(theme.formatVersion == 4)
    // What it cannot hold is listed: bound faces, the tile and the token source.
    #expect(export.lost.contains { $0.hasPrefix("font sans.source.bold: ") && $0.contains("source-sans-3/bold") })
    #expect(export.lost.contains { $0.hasPrefix("surface surface.header: TIL-0001 dots.fine") && $0.contains("primary color.pattern") })
    #expect(export.lost.contains { $0.hasPrefix("tokens: ") })
    // A library imports it as a personal copy; the project sources stay as they were.
    let folder = try Petrol.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("petrol-theme.json")
    try export.data.write(to: file)
    let imported = try ThemeLibrary(root: folder.appendingPathComponent("library")).importTheme(at: file)
    #expect(try ResolvedTheme(imported).light == compiled.resolved.light)
    #expect(try Petrol.sources() == before)
}
