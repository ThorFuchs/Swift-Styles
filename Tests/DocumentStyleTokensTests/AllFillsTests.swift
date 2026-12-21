// SPDX-License-Identifier: Apache-2.0
// Petrol acceptance over the whole tile catalog: every one of the 58 fills, bound through the
// Surface Studio's channels, compiles and reaches CSS, Typst and SVG in both modes, with text
// contrast checked on the real colours. Nothing is skipped: a pattern that fails is named.
import ColorKit
import DesignTokensCore
import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Paint
import Testing

@Test func everyCatalogFillReachesEveryTargetInBothModes() throws {
    let catalog = try TileCatalog.bundled()
    #expect(catalog.patterns.count == 58)
    let channelTokens: [String: TokenPath] = ["background": "color.paper", "primary": "color.pattern",
                                              "secondary": "color.pattern", "tertiary": "color.paper"]
    var failed: [String] = []
    var drawn = 0
    for pattern in catalog.patterns {
        var draft = StyleProjectDraft(sources: try Petrol.sources())
        try draft.setTile("surface.header", pattern: pattern.id, catalog: catalog)
        for name in SurfaceStudio.channelNames {
            let used = SurfaceStudio.required(pattern).contains(name)
            try draft.setTileChannel("surface.header", channel: name, token: used ? channelTokens[name] : nil)
        }
        let compiled: CompiledStyleProject
        do { compiled = try draft.sources.compile() } catch {
            failed.append("\(pattern.id) compile: \(error)")
            continue
        }
        let errors = compiled.diagnostics.filter { $0.severity == .error || $0.code == "tile-low-contrast" }
        if !errors.isEmpty { failed.append("\(pattern.id): \(errors.map(\.code))") }
        if CompiledStyleProject.tileContrast(compiled.resolved, tiles: compiled.tiles).contains(where: { $0.ratio < 4.5 }) {
            failed.append("\(pattern.id): text contrast below 4.5:1")
        }
        guard let use = compiled.tiles.first, use.pattern.id == pattern.id else {
            failed.append("\(pattern.id): no tile use")
            continue
        }
        for mode in ThemeMode.allCases {
            let css = try compiled.css(mode: mode)
            if css.diagnostics.contains(where: { $0.severity == .error })
                || !css.source.contains("data:image/svg+xml") || !css.source.contains("\(pattern.id) \(pattern.key) */") {
                failed.append("\(pattern.id) CSS \(mode)")
            }
            let svg = try CompiledStyleProject.tileAreaSVG(use, mode: mode)
            if !svg.hasPrefix("<svg") || !svg.contains("fill") { failed.append("\(pattern.id) SVG \(mode)") } else { drawn += 1 }
        }
        if try CompiledStyleProject.tileAreaSVG(use, mode: .light) == CompiledStyleProject.tileAreaSVG(use, mode: .dark) {
            failed.append("\(pattern.id): light and dark draw the same colours")
        }
        let typst = try compiled.typst(availableFamilies: ["Source Sans 3"])
        if !typst.style.source.contains("tiling(") || typst.style.diagnostics.contains(where: { $0.severity == .error }) {
            failed.append("\(pattern.id) Typst")
        }
    }
    #expect(failed.isEmpty, "\(failed.count) fills failed: \(failed.joined(separator: "; "))")
    #expect(drawn == 116, "58 fills × 2 modes drawn")
}
