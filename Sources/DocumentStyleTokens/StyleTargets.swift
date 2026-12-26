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

    /// Whether a target draws the tile itself on the use's role in this profile.
    static func drawsTile(_ use: TileUse, target: String) -> Bool {
        unsupportedReason(use, target: target) == nil
    }

    /// Why a target cannot draw the tile on its role, or `nil` when it can.
    static func unsupportedReason(_ use: TileUse, target: String) -> String? {
        if target == "typst" {
            guard use.role == .tableHeaderRow else { return "\(target) draws no tile on \(use.role.rawValue)" }
            if let rotation = use.paint.rotation, rotation.truncatingRemainder(dividingBy: 360) != 0 {
                return "Typst tilings are axis-aligned and cannot draw the rotation \(TypstNumber.format(rotation))°"
            }
            return nil
        }
        return tileSelectors[use.role] == nil ? "\(target) draws no tile on \(use.role.rawValue)" : nil
    }

    /// Whether a tile needs the whole-area SVG in CSS: a rotated lattice does not repeat as an axis-aligned cell.
    static func isRotated(_ use: TileUse) -> Bool {
        (use.paint.rotation ?? 0).truncatingRemainder(dividingBy: 360) != 0
    }

    /// The tile over a whole box as one SVG without intrinsic size: the pattern keeps its own
    /// translation and rotation, and the image stretches to the box without scaling the pattern.
    public static func tileAreaSVG(_ use: TileUse, mode: ThemeMode) throws -> String {
        let pattern = try use.pattern.svgPattern(id: "cell", fill: use.fills[mode]!)
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100%\" height=\"100%\">"
            + "<defs>\(pattern)</defs><rect width=\"100%\" height=\"100%\" fill=\"url(#cell)\"/></svg>"
    }

    /// A warning for each value the style sets and the target drops.
    func lossDiagnostics(_ target: ThemeTarget) -> [StyleDiagnostic] {
        resolved.losses(in: target).map {
            StyleDiagnostic(
                .warning, "property-not-supported", subject: "\($0.role.rawValue).\($0.property.rawValue)",
                target: target.rawValue, $0.reason)
        }
    }

    func tileDiagnostics(target: String) -> [StyleDiagnostic] {
        var result: [StyleDiagnostic] = []
        for use in tiles {
            if let reason = Self.unsupportedReason(use, target: target) {
                if let colors = use.fallbackColors, sheet.targets.paintFallback == "allowed", use.paint.required != true {
                    result.append(StyleDiagnostic(
                        .warning, "tile-fallback-used", subject: use.role.rawValue, target: target,
                        "\(reason); the profile allows the fallback "
                            + "\(use.paint.fallback!.description) (light \(colors[.light]!), dark \(colors[.dark]!))"))
                } else {
                    result.append(StyleDiagnostic(
                        .warning, "tile-role-unsupported", subject: use.role.rawValue, target: target,
                        "\(reason); this preview shows the background color"))
                }
            }
        }
        return result
    }

    /// What stops a strict export to `target` (`css` or `typst`) before anything is written. Font faces are
    /// checked separately with ``ResourceEvidence``. Empty means the paints and family names are verified.
    public func exportFindings(target: String) -> [StyleDiagnostic] {
        var result: [StyleDiagnostic] = []
        func refuse(_ code: String, _ subject: String, _ detail: String) {
            result.append(StyleDiagnostic(.error, code, subject: subject, target: target, detail))
        }
        for use in tiles {
            switch use.catalogFile {
            case "exact": break
            case "changed": refuse("paint-identity-unverified", use.binding, "the catalog file bytes differ from the binding")
            case "unverifiable": refuse("paint-identity-unverified", use.binding, "the catalog file was not found to check")
            default: refuse("paint-identity-unverified", use.binding, "the binding records no catalogSHA256")
            }
            if !use.geometryMatches {
                refuse("paint-identity-unverified", use.binding, "the catalog geometry differs from catalogDigest")
            }
            guard !Self.drawsTile(use, target: target) else { continue }
            if use.paint.required == true {
                refuse("tile-required-unsupported", use.role.rawValue, "\(use.binding) is required and \(target) cannot draw it here")
            } else if use.fallbackColors == nil {
                refuse("tile-fallback-missing", use.role.rawValue, "\(target) cannot draw \(use.binding) and it names no fallback")
            } else if sheet.targets.paintFallback != "allowed" {
                refuse("tile-fallback-not-allowed", use.role.rawValue, "the profile does not allow the fallback of \(use.binding)")
            }
        }
        if target == "typst" {
            // Typst selects by nameID 1. For Regular, Bold and their italics that is the family name; other
            // weights carry their own name, which the provider has not verified yet.
            for (selector, binding) in boundFaces where ![400, 700].contains(binding.weight) {
                refuse("typst-family-name-unverified", selector,
                       "\(binding.faceID) has weight \(binding.weight); its Typst family name is not verified")
            }
        }
        return result
    }

    /// The first line of a target file that a strict export would refuse.
    func previewLabel(target: String, comment: String) -> String {
        let findings = exportFindings(target: target)
        guard !findings.isEmpty else { return "" }
        return "\(comment) PREVIEW, not a strict export: \(Set(findings.map(\.code)).sorted().joined(separator: ", "))\n"
    }

    /// A style sheet for one mode: DocumentStyles' rules, `@font-face` rules for the bound faces
    /// and tile backgrounds. `fontBaseURL` is where the host serves the verified font files.
    public func css(mode: ThemeMode, scope: String = "main", fontBaseURL: String = "fonts") throws -> StyleTargetOutput {
        var css = "/* \(name) · \(profile) · css · \(mode.rawValue) · style \(resolved.styleIdentity.prefix(16)) */\n"
        css += previewLabel(target: "css", comment: "/*").replacingOccurrences(of: "\n", with: " */\n")
        for binding in boundFaces.map(\.binding) {
            let file = binding.file.split(separator: "/").last.map(String.init) ?? binding.file
            // Characters that end a URL's path. The string takes care of the rest.
            let path = [("%", "%25"), ("#", "%23"), ("?", "%3F")].reduce(file) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            css += "@font-face { font-family: \(CSSThemeProjector.string(binding.familyName)); "
                + "src: url(\(CSSThemeProjector.string("\(fontBaseURL)/\(path)"))) format('opentype'); "
                + "font-weight: \(binding.weight); font-style: \(binding.style == "italic" ? "italic" : "normal"); }\n"
        }
        css += CSSThemeProjector.stylesheet(for: resolved, mode: mode, scope: scope)
        // DocumentStyles' CSS colors the rules and leaves their geometry to the host; this profile
        // draws the same rules as style.typ: one 0.5 pt line below each table row.
        css += "\(scope) table { border-collapse: collapse; }\n"
        css += "\(scope) th, \(scope) td { border: 0; border-bottom: \(Self.tableRule) solid var(--theme-rule); }\n"
        for use in tiles {
            guard let selector = Self.tileSelectors[use.role] else { continue }
            let fill = use.fills[mode]!
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " =:/.-_,()"))
            if Self.isRotated(use) {
                let encoded = try Self.tileAreaSVG(use, mode: mode).addingPercentEncoding(withAllowedCharacters: allowed)!
                css += "\(scope) \(selector) { background-image: url(\"data:image/svg+xml,\(encoded)\"); "
                    + "background-size: 100% 100%; background-repeat: no-repeat; background-position: 0 0; } "
                    + "/* \(use.binding): \(use.pattern.id) \(use.pattern.key) rotated */\n"
            } else {
                let encoded = try Self.tileCellSVG(use, mode: mode).addingPercentEncoding(withAllowedCharacters: allowed)!
                let w = TypstNumber.format(fill.cellWidth), h = TypstNumber.format(fill.cellHeight)
                css += "\(scope) \(selector) { background-image: url(\"data:image/svg+xml,\(encoded)\"); "
                    + "background-size: \(w)px \(h)px; background-position: 0 0; } "
                    + "/* \(use.binding): \(use.pattern.id) \(use.pattern.key) */\n"
            }
        }
        return StyleTargetOutput(source: css, diagnostics: lossDiagnostics(.css) + tileDiagnostics(target: "css") + tableRuleNote(target: "css"))
    }

    /// The table rule of the document profile, in both targets.
    static let tableRule = "0.5pt"

    /// The color of the table rules: the table's foreground, else the theme's rule color.
    public func tableRuleColor(mode: ThemeMode) -> String {
        let chosen = mode == .light ? resolved.light : resolved.dark
        return (chosen.style(for: .table).foreground ?? chosen.rule).hex
    }

    func tableRuleNote(target: String) -> [StyleDiagnostic] {
        [StyleDiagnostic(
            .note, "table-rules-profile", subject: "table", target: target,
            "\(Self.tableRule) rule below each row in \(tableRuleColor(mode: .light)) / \(tableRuleColor(mode: .dark)); "
                + "no vertical rules and none above the header")]
    }

    /// A Typst theme module (`theme.typ`) from DocumentStyles and a wrapper (`style.typ`) that
    /// adds the tiles. CSS pixels become points once here: `ptPerPx` 0.75 makes 16 px 12 pt.
    public func typst(availableFamilies: Set<String>) throws -> (theme: StyleTargetOutput, style: StyleTargetOutput) {
        let module = TypstThemeProjector.module(
            for: resolved, options: TypstThemeOptions(availableFamilies: availableFamilies, generator: "Swift-Styles"))
        var themeDiagnostics = module.diagnostics.map {
            StyleDiagnostic(.warning, $0.issue.rawValue, subject: $0.role.rawValue, target: "typst", $0.detail)
        }
        themeDiagnostics += lossDiagnostics(.typst)
        for family in module.missingFamilies {
            themeDiagnostics.append(StyleDiagnostic(
                .warning, "font-family-unavailable", subject: family, target: "typst",
                "not among the verified families; Typst uses its fallback"))
        }
        let ptPerPx = sheet.targets.typst.ptPerPx
        var lines = [
            "// \(name) · \(profile) · typst · style \(resolved.styleIdentity.prefix(16))",
        ] + previewLabel(target: "typst", comment: "//").split(separator: "\n").map(String.init) + [
            "#import \"theme.typ\": theme",
            "",
            "#let paints = (",
        ]
        for mode in ThemeMode.allCases {
            let drawn = tiles.filter { $0.role == .tableHeaderRow && Self.drawsTile($0, target: "typst") }
            // An empty dictionary is `(:)` in Typst; `()` would be an empty array.
            guard !drawn.isEmpty else {
                lines.append("  \(mode == .light ? "light" : "dark"): (:),")
                continue
            }
            lines.append("  \(mode == .light ? "light" : "dark"): (")
            for use in drawn {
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
        // theme.typ sets the paragraph gap as leading + margin. The table follows the same gap,
        // as CSS collapses its zero top margin into it, and keeps its rule off the descenders.
        let paragraph = resolved.light.style(for: .paragraph)
        let leadingEm = max((paragraph.layout.leading ?? resolved.light.leading) - 0.7, 0.1)
        let after = paragraph.layout.after ?? resolved.light.paragraphSpacing
        let afterPt = (after.unit == .rem ? after.value * sheet.targets.css.pxPerRem : after.value) * ptPerPx
        let gap = "\(TypstNumber.format(leadingEm))em + \(TypstNumber.format(afterPt))pt"
        lines.append("  show table: set block(above: \(gap))")
        let rules = "(light: rgb(\"\(tableRuleColor(mode: .light))\"), dark: rgb(\"\(tableRuleColor(mode: .dark))\"))"
        lines.append("  set table(stroke: (x, y) => (bottom: \(Self.tableRule) + \(rules).at(mode)))")
        let headerTile = tiles.contains { $0.role == .tableHeaderRow && Self.drawsTile($0, target: "typst") }
        if headerTile {
            lines.append("  set table(fill: (_, y) => if y == 0 { paints.at(mode).header-row })")
        }
        lines.append("  body")
        lines.append("}")
        var styleDiagnostics = tileDiagnostics(target: "typst") + tableRuleNote(target: "typst")
        for (role, name) in [
            (DocumentStyleRole.table, "table"), (.tableBodyRow, "body row"), (.tableBodyCell, "body cell"),
        ] where headerTile && resolved.light.style(for: role).surface != nil {
            styleDiagnostics.append(StyleDiagnostic(
                .warning, "table-fill-replaced", subject: role.rawValue, target: "typst",
                "the header tile replaces Typst's table fill; the \(name) surface is not drawn"))
        }
        return (StyleTargetOutput(source: module.source, diagnostics: themeDiagnostics),
                StyleTargetOutput(source: lines.joined(separator: "\n") + "\n", diagnostics: styleDiagnostics))
    }

    /// Every bound face once, by selector.
    public var boundFaces: [(selector: String, binding: FontResourceBinding)] {
        var seen = Set<String>()
        return families.values.flatMap { $0.map { ($0.key, $0.value) } }.sorted { $0.0 < $1.0 }
            .filter { seen.insert($0.1.sha256 + "#\($0.1.faceIndex)").inserted }
            .map { (selector: $0.0, binding: $0.1) }
    }

    /// Font requests, one per text role, pinned to the bound face for its weight and slant. A role
    /// whose weight has no bound face asks for a face nothing provides, so it stays unverified.
    @_spi(ResourceEvidence)
    public func fontRequests(mode: ThemeMode) -> [FontUseRequest] {
        let resolvedMode = resolved.mode(mode)
        let body = resolvedMode.style(for: .body)
        return faces.map { use in
            let size = resolvedMode.style(for: use.role).size ?? body.size ?? ThemeLength(1, .rem)
            let any = families[use.familyName]?.values.first
            return FontUseRequest(
                use: use.role.rawValue, familyName: use.familyName,
                familyID: use.binding?.familyID ?? any?.familyID,
                faceID: use.binding?.faceID ?? "\(any?.familyID ?? use.familyName)/\(use.weight)\(use.italic ? "-italic" : "")",
                sha256: use.binding?.sha256, generic: use.binding?.generic ?? any?.generic ?? .serif,
                size: (size.unit == .rem ? size.value * sheet.targets.css.pxPerRem : size.value) * sheet.targets.typst.ptPerPx)
        }
    }

    /// The canonical text of every effective tile binding in a mode: pattern, catalog and colors.
    public func paintCanonicalText(mode: ThemeMode) -> String {
        tiles.sorted { $0.role.rawValue < $1.role.rawValue }.map { use in
            let fill = use.fills[mode]!
            let colors = use.pattern.channels.map { "\($0.rawValue)=\((try? fill.colors[$0]!.hex()) ?? "?")" }
            return "tile \(use.role.rawValue) \(use.pattern.id) \(use.paint.catalogDigest) cell=\(fill.cellWidth)x\(fill.cellHeight) "
                + "\(fill.anchorX == 0 && fill.anchorY == 0 ? "" : "anchor=\(fill.anchorX),\(fill.anchorY) ")"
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
