// SPDX-License-Identifier: Apache-2.0
// Target projections of a compiled style project. Text styling comes from DocumentStyles'
// own CSS and Typst projectors; this file adds what only the project knows: bound font faces
// and tile paints, unit conversion at the target boundary, and diagnostics for what a
// target cannot show.
import ColorKit
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
import Foundation
import Paint

/// A generated target file with the diagnostics of its projection.
public struct StyleTargetOutput: Equatable, Sendable {
    public var source: String
    public var diagnostics: [StyleDiagnostic]
}

extension CompiledStyleProject {
    /// CSS selectors of the roles a tile can fill in the first profile.
    static let tileSelectors: [DocumentStyleRole: String] = [
        .tableHeaderRow: "thead tr", .tableBodyRow: "tbody tr", .tableHeader: "th", .tableBodyCell: "td",
        .table: "table", .code: "pre", .quote: "blockquote",
    ]

    /// One cell of a tile as a standalone SVG, from Swift-Color's single SVG emitter.
    public static func tileCellSVG(_ use: TileUse, mode: ThemeMode) throws -> String {
        let fill = use.fills[mode]!
        let pattern = try use.pattern.svgPattern(id: "cell", fill: fill)
        func n(_ v: Double) -> String { TypstNumber.format(v) }
        let w = n(fill.cellWidth), h = n(fill.cellHeight)
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\">"
            + "<defs>\(pattern)</defs><rect width=\"\(w)\" height=\"\(h)\" fill=\"url(#cell)\"/></svg>"
    }

    func tileDiagnostics(target: String) -> [StyleDiagnostic] {
        var result: [StyleDiagnostic] = []
        for use in tiles {
            if Self.tileSelectors[use.role] == nil || (target == "typst" && use.role != .tableHeaderRow) {
                result.append(StyleDiagnostic(
                    .warning, "tile-role-unsupported", subject: use.role.rawValue, target: target,
                    "\(target) draws tiles only on the table header row in this profile; the background color is used"))
            }
            if let rotation = use.paint.rotation, rotation != 0 {
                result.append(StyleDiagnostic(
                    .warning, "tile-rotation-unsupported", subject: use.binding, target: target,
                    "rotation \(rotation)° is not drawn; cell tiling repeats an axis-aligned cell"))
            }
        }
        return result
    }

    /// A style sheet for one mode: DocumentStyles' rules, `@font-face` rules for the bound faces
    /// and tile backgrounds. `fontBaseURL` is where the host serves the verified font files.
    public func css(mode: ThemeMode, scope: String = "main", fontBaseURL: String = "fonts") throws -> StyleTargetOutput {
        var css = "/* \(name) · \(profile) · css · \(mode.rawValue) · style \(resolved.styleIdentity.prefix(16)) */\n"
        var seen = Set<String>()
        for use in fonts where seen.insert(use.binding.sha256).inserted {
            let file = use.binding.file.split(separator: "/").last.map(String.init) ?? use.binding.file
            css += "@font-face { font-family: '\(use.binding.familyName)'; src: url('\(fontBaseURL)/\(file)') format('opentype'); "
                + "font-weight: \(use.binding.weight); font-style: \(use.binding.style == "italic" ? "italic" : "normal"); }\n"
        }
        css += CSSThemeProjector.stylesheet(for: resolved, mode: mode, scope: scope)
        for use in tiles {
            guard let selector = Self.tileSelectors[use.role] else { continue }
            let fill = use.fills[mode]!
            let svg = try Self.tileCellSVG(use, mode: mode)
            let encoded = svg.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: " =:/.-_,()")))!
            let size = TypstNumber.format(fill.cellWidth)
            css += "\(scope) \(selector) { background-image: url(\"data:image/svg+xml,\(encoded)\"); "
                + "background-size: \(size)px \(size)px; background-position: 0 0; } "
                + "/* \(use.binding): \(use.pattern.id) \(use.pattern.key) */\n"
        }
        return StyleTargetOutput(source: css, diagnostics: tileDiagnostics(target: "css"))
    }

    /// A Typst theme module (`theme.typ`) from DocumentStyles and a wrapper (`style.typ`) that
    /// adds the tiles. CSS pixels become points once here: `ptPerPx` 0.75 makes 16 px 12 pt.
    public func typst(availableFamilies: Set<String>) throws -> (theme: StyleTargetOutput, style: StyleTargetOutput) {
        let module = TypstThemeProjector.module(
            for: resolved, options: TypstThemeOptions(availableFamilies: availableFamilies, generator: "Swift-Styles"))
        var themeDiagnostics = module.diagnostics.map {
            StyleDiagnostic(.warning, $0.issue.rawValue, subject: $0.role.rawValue, target: "typst", $0.detail)
        }
        for family in module.missingFamilies {
            themeDiagnostics.append(StyleDiagnostic(
                .warning, "font-family-unavailable", subject: family, target: "typst",
                "not among the verified families; Typst uses its fallback"))
        }
        let ptPerPx = sheet.targets.typst.ptPerPx
        var lines = [
            "// \(name) · \(profile) · typst · style \(resolved.styleIdentity.prefix(16))",
            "#import \"theme.typ\": theme",
            "",
            "#let paints = (",
        ]
        for mode in ThemeMode.allCases {
            lines.append("  \(mode == .light ? "light" : "dark"): (")
            for use in tiles where use.role == .tableHeaderRow {
                let fill = use.fills[mode]!
                let w = TypstNumber.format(fill.cellWidth * ptPerPx), h = TypstNumber.format(fill.cellHeight * ptPerPx)
                let svg = try Self.tileCellSVG(use, mode: mode).replacingOccurrences(of: "\"", with: "\\\"")
                lines.append("    header-row: tiling(size: (\(w)pt, \(h)pt), relative: \"parent\")[#image(bytes(\"\(svg)\"), format: \"svg\", width: \(w)pt, height: \(h)pt)],")
            }
            lines.append("  ),")
        }
        lines.append(")")
        lines.append("")
        lines.append("#let document-style(mode: \"light\", body) = {")
        lines.append("  show: theme.with(mode: mode)")
        // CSS adds a paragraph's margin to its line box; Typst's `par.spacing` replaces the
        // leading between the last and first lines. The same visible gap needs leading + margin.
        // The table follows the same gap, as CSS collapses its zero top margin into it.
        let paragraph = resolved.light.style(for: .paragraph)
        let leadingEm = max((paragraph.layout.leading ?? resolved.light.leading) - 0.7, 0.1)
        let after = paragraph.layout.after ?? resolved.light.paragraphSpacing
        let afterPt = (after.unit == .rem ? after.value * sheet.targets.css.pxPerRem : after.value) * ptPerPx
        let gap = "\(TypstNumber.format(leadingEm))em + \(TypstNumber.format(afterPt))pt"
        lines.append("  set par(spacing: \(gap))")
        lines.append("  show table: set block(above: \(gap))")
        if tiles.contains(where: { $0.role == .tableHeaderRow }) {
            lines.append("  set table(fill: (_, y) => if y == 0 { paints.at(mode).header-row })")
        }
        lines.append("  body")
        lines.append("}")
        var styleDiagnostics = tileDiagnostics(target: "typst")
        styleDiagnostics.append(StyleDiagnostic(
            .note, "paragraph-gap-corrected", subject: "paragraph", target: "typst",
            "theme.typ sets par.spacing to the CSS margin alone, which renders without a visible gap; style.typ uses leading + margin"))
        if tiles.contains(where: { $0.role == .tableHeaderRow }), resolved.light.style(for: .tableBodyRow).surface != nil {
            styleDiagnostics.append(StyleDiagnostic(
                .warning, "table-fill-replaced", subject: "table.body-row", target: "typst",
                "the header tile replaces Typst's table fill; the body row surface is not drawn"))
        }
        return (StyleTargetOutput(source: module.source, diagnostics: themeDiagnostics),
                StyleTargetOutput(source: lines.joined(separator: "\n") + "\n", diagnostics: styleDiagnostics))
    }

    /// Font requests pinned to the bound face, one per role that uses a bound font.
    @_spi(ResourceEvidence)
    public func fontRequests(mode: ThemeMode) -> [FontUseRequest] {
        let resolvedMode = resolved.mode(mode)
        return fonts.map { use in
            let size = resolvedMode.style(for: use.role).size ?? ThemeLength(1, .rem)
            return FontUseRequest(
                use: use.role.rawValue, familyName: use.binding.familyName, familyID: use.binding.familyID,
                faceID: use.binding.faceID, sha256: use.binding.sha256, generic: use.binding.generic,
                size: (size.unit == .rem ? size.value * sheet.targets.css.pxPerRem : size.value) * sheet.targets.typst.ptPerPx)
        }
    }

    /// The canonical text of every effective tile binding in a mode: pattern, catalog and colors.
    public func paintCanonicalText(mode: ThemeMode) -> String {
        tiles.sorted { $0.role.rawValue < $1.role.rawValue }.map { use in
            let fill = use.fills[mode]!
            let colors = use.pattern.channels.map { "\($0.rawValue)=\((try? fill.colors[$0]!.hex()) ?? "?")" }
            return "tile \(use.role.rawValue) \(use.pattern.id) \(use.paint.catalogDigest) cell=\(fill.cellWidth)x\(fill.cellHeight) "
                + "phase=\(fill.phaseX),\(fill.phaseY) rot=\(fill.rotation) \(colors.joined(separator: " "))"
        }.joined(separator: "\n")
    }

    /// The output key of one target in one mode: style identity and revision (via the font
    /// evidence), mode, root size, profile, renderer and the effective font and tile bindings.
    @_spi(ResourceEvidence)
    public func outputKey(mode: ThemeMode, renderer: String, availability: FontAvailabilitySnapshot,
                          purpose: ResourceEvidencePurpose) -> (text: String, paint: String, output: String) {
        let evidence = ResourceEvidence(
            theme: resolved, mode: mode, profileVersion: "\(profile) rem=\(sheet.targets.css.pxPerRem)",
            rendererVersion: renderer, requests: fontRequests(mode: mode), availability: availability, purpose: purpose)
        let text = SHA256Digest.hex(of: Data("revision \(resolved.revision)\n\(evidence.canonicalText)".utf8))
        let paint = SHA256Digest.hex(of: Data(paintCanonicalText(mode: mode).utf8))
        return (text, paint, SHA256Digest.hex(of: Data("\(text)\n\(paint)".utf8)))
    }
}

/// Number formatting shared by the generated targets.
enum TypstNumber {
    static func format(_ value: Double) -> String {
        let r = (value * 1e6).rounded() / 1e6
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}
