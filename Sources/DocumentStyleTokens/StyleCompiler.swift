// SPDX-License-Identifier: Apache-2.0
// Compiles a style project (DTCG source, resource bindings, styles, assignments) into a
// DocumentStyles theme plus the resource uses that the theme model cannot hold (bound font
// faces and tile paints). DocumentStyles itself stays free of tokens and paint.
import ColorKit
import DesignTokensCore
import DocumentStyles
import Foundation
import Paint

/// A finding about a style project. Errors stop compilation; warnings and notes travel with
/// the output so a target can show why it differs from the source.
public struct StyleDiagnostic: Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Severity: String, Codable, Sendable, Comparable {
        case note, warning, error
        public static func < (a: Severity, b: Severity) -> Bool {
            [Severity.note, .warning, .error].firstIndex(of: a)! < [Severity.note, .warning, .error].firstIndex(of: b)!
        }
    }

    public var severity: Severity
    /// A stable code such as `property-not-allowed`.
    public var code: String
    /// The role, style, token or binding concerned.
    public var subject: String
    /// The target (`css`, `typst`, `theme`), if the finding belongs to one.
    public var target: String?
    public var detail: String

    public init(_ severity: Severity, _ code: String, subject: String, target: String? = nil, _ detail: String) {
        self.severity = severity
        self.code = code
        self.subject = subject
        self.target = target
        self.detail = detail
    }

    public var description: String {
        "\(severity.rawValue) \(code) [\(subject)\(target.map { " @\($0)" } ?? "")]: \(detail)"
    }
}

public enum StyleCompileError: Error, Equatable, Sendable {
    case invalidFormat(String)
    case failed([StyleDiagnostic])
}

/// A digest of the tile geometry in a catalog: IDs, keys, channels and every operation. It
/// changes when geometry changes, not when JSON formatting does.
public enum TileCatalogDigest {
    public static func digest(_ catalog: TileCatalog) -> String {
        var lines = ["tile-catalog-geometry/1"]
        func n(_ v: Double) -> String { String(v) }
        for pattern in catalog.patterns {
            var line = "\(pattern.id) \(pattern.key) \(pattern.family) ch=\(pattern.channels.map(\.rawValue))"
            for op in pattern.operations {
                switch op.primitive {
                case let .rectangle(x, y, w, h): line += " r\(op.channel.rawValue):\([x, y, w, h].map(n))"
                case let .circle(x, y, r): line += " c\(op.channel.rawValue):\([x, y, r].map(n))"
                case let .polygon(v): line += " p\(op.channel.rawValue):\(v.map(n))"
                }
            }
            lines.append(line)
        }
        return SHA256Digest.hex(of: Data(lines.joined(separator: "\n").utf8))
    }
}

/// The value of one resolved role property and the token or binding it came from.
public struct RolePropertySource: Codable, Equatable, Sendable {
    /// The style in the inheritance chain that set the property.
    public var style: String
    /// The token path or resource selector.
    public var source: String

    public init(style: String, source: String) {
        self.style = style
        self.source = source
    }
}

/// How one role was styled: the assigned style, its chain and where each property came from.
public struct RoleResolution: Codable, Equatable, Sendable {
    public var role: String
    public var chain: [String]
    /// Property name (`typography`, `font`, …) → origin. Removed properties are absent.
    public var properties: [String: RolePropertySource]
}

/// A font face one role uses.
public struct FontUse: Equatable, Sendable {
    public var role: DocumentStyleRole
    public var selector: String
    public var binding: FontResourceBinding
}

/// A tile surface one role uses, ready for a target.
public struct TileUse: Equatable, Sendable {
    public var role: DocumentStyleRole
    public var binding: String
    public var paint: PaintBinding
    public var pattern: TilePattern
    /// The fill per mode, in CSS pixels.
    public var fills: [ThemeMode: TileFill]
}

/// A compiled style project.
public struct CompiledStyleProject: Sendable {
    public var name: String
    public var profile: String
    public var sheet: StyleSheetDocument
    public var resources: StyleResourceBindings
    /// Resolved DTCG values per mode.
    public var tokens: [ThemeMode: PortableTheme]
    /// The generated DocumentStyles theme. A tile surface is held as its background color.
    public var theme: StyleTheme
    public var resolved: ResolvedTheme
    public var roles: [RoleResolution]
    public var fonts: [FontUse]
    public var tiles: [TileUse]
    public var diagnostics: [StyleDiagnostic]
}

extension CompiledStyleProject {
    /// Compiles the three source documents. `overrides` are document deviations applied after
    /// the role assignments, in DocumentStyles' own override rules.
    public static func compile(
        resolver: DTCGResolver, resources: StyleResourceBindings, sheet: StyleSheetDocument,
        overrides: DocumentStyleOverrides = .init(), revision: Int = 0, catalog: TileCatalog? = nil
    ) throws -> CompiledStyleProject {
        guard sheet.format == StyleSheetDocument.format else { throw StyleCompileError.invalidFormat(sheet.format) }
        guard resources.format == StyleResourceBindings.format else {
            throw StyleCompileError.invalidFormat(resources.format)
        }
        var compiler = Compiler(sheet: sheet, resources: resources)
        try compiler.resolveModes(resolver)
        try compiler.build(catalog: catalog ?? TileCatalog.bundled())
        let diagnostics = compiler.diagnostics
        if diagnostics.contains(where: { $0.severity == .error }) { throw StyleCompileError.failed(diagnostics) }
        var theme = compiler.theme()
        theme.revision = revision
        let resolved: ResolvedTheme
        do {
            resolved = try ResolvedTheme(theme, overrides: overrides)
        } catch {
            throw StyleCompileError.failed(
                diagnostics + [StyleDiagnostic(.error, "theme-invalid", subject: sheet.name, target: "theme", "\(error)")])
        }
        let findings = diagnostics + Self.resolvedFindings(resolved, compiler: compiler)
        return CompiledStyleProject(
            name: sheet.name, profile: sheet.profile, sheet: sheet, resources: resources, tokens: compiler.tokens,
            theme: theme, resolved: resolved, roles: compiler.roles, fonts: compiler.fontUses,
            tiles: compiler.tileUses, diagnostics: findings.sorted { ($0.subject, $0.code) < ($1.subject, $1.code) })
    }
}

extension CompiledStyleProject {
    /// Findings that need the resolved theme: weights without a bound face, and text over tiles.
    fileprivate static func resolvedFindings(_ resolved: ResolvedTheme, compiler: Compiler) -> [StyleDiagnostic] {
        var result: [StyleDiagnostic] = []
        var weights: [String: Set<Int>] = [:]
        for use in compiler.fontUses { weights[use.binding.familyName, default: []].insert(use.binding.weight) }
        let body = resolved.light.style(for: .body)
        var missing: [String: [String]] = [:]
        for style in resolved.light.styles {
            guard let family = (style.font ?? body.font)?.family, let bound = weights[family] else { continue }
            // Both projectors bold the header cell when the theme sets no weight.
            let fallback: StyleFontWeight = style.role == .tableHeader ? .bold : .normal
            let wanted: Int =
                switch style.text.weight ?? fallback {
                case .normal: 400
                case .medium: 500
                case .semibold: 600
                case .bold, .bolder: 700
                }
            if !bound.contains(wanted) { missing["\(family) \(wanted)", default: []].append(style.role.rawValue) }
        }
        for (face, roles) in missing.sorted(by: { $0.key < $1.key }) {
            result.append(StyleDiagnostic(
                .warning, "face-weight-missing", subject: face,
                "no bound face for \(roles.joined(separator: ", ")); browsers synthesize the weight, Typst uses the nearest bound face"))
        }
        for use in compiler.tileUses {
            for mode in ThemeMode.allCases {
                let resolvedMode = resolved.mode(mode)
                let text = resolvedMode.style(for: .tableHeader).foreground ?? resolvedMode.style(for: .body).foreground
                    ?? resolvedMode.ink
                let ratios = use.pattern.channels.compactMap { channel in
                    (try? use.fills[mode]?.colors[channel]?.hex()).flatMap { $0 }.flatMap { ThemeHex.contrast(text.hex, $0) }
                }
                if let worst = ratios.min(), worst < 4.5 {
                    result.append(StyleDiagnostic(
                        .warning, "tile-low-contrast", subject: use.binding,
                        "\(mode.rawValue): text \(text.hex) over \(use.pattern.key) reaches \(String(format: "%.2f", worst)):1 on one channel"))
                }
            }
        }
        return result
    }
}

private struct Compiler {
    let sheet: StyleSheetDocument
    let resources: StyleResourceBindings
    var tokens: [ThemeMode: PortableTheme] = [:]
    var diagnostics: [StyleDiagnostic] = []
    var fonts: [String: ThemeFont] = [:]
    var colors: [String: ThemeColor] = [:]
    var scales: [String: ThemeScale] = [:]
    var surfaces: [String: ThemeSurface] = [:]
    var styles: [ThemeRoleStyle] = []
    var roles: [RoleResolution] = []
    var fontUses: [FontUse] = []
    var tileUses: [TileUse] = []

    init(sheet: StyleSheetDocument, resources: StyleResourceBindings) {
        self.sheet = sheet
        self.resources = resources
    }

    mutating func error(_ code: String, _ subject: String, _ detail: String) {
        diagnostics.append(StyleDiagnostic(.error, code, subject: subject, detail))
    }

    /// Light and dark come from the `mode` modifier (or `appearance`, its legacy name).
    mutating func resolveModes(_ resolver: DTCGResolver) throws {
        let modifiers = resolver.modifiers
        guard let axis = ["mode", "appearance"].first(where: { modifiers[$0] != nil }) else {
            throw StyleCompileError.failed([StyleDiagnostic(
                .error, "mode-axis-missing", subject: "resolver", "a `mode` modifier with light and dark is required")])
        }
        for (mode, name) in [(ThemeMode.light, "light"), (.dark, "dark")] {
            guard modifiers[axis]?.contains(name) == true else {
                throw StyleCompileError.failed([StyleDiagnostic(
                    .error, "mode-context-missing", subject: "\(axis)=\(name)", "the mode axis needs this context")])
            }
            tokens[mode] = try resolver.resolveStrict(context: [axis: name])
        }
    }

    func value(_ path: TokenPath, _ mode: ThemeMode) -> PortableTokenValue? { tokens[mode]?[path] }

    /// The theme resource ID for a token path or selector, from the explicit name table.
    mutating func resourceID(_ key: String, prefix: String, suffix: String = "") -> String? {
        guard let name = sheet.resourceNames[key] else {
            error("resource-unnamed", key, "add `\(key)` to resourceNames; IDs are never derived from token paths")
            return nil
        }
        return "\(prefix)/\(name)\(suffix)"
    }

    /// A value that must be the same in both modes, such as a size.
    mutating func modeInvariant<T: Equatable>(_ path: TokenPath, _ extract: (PortableTokenValue) -> T?, kind: String) -> T? {
        guard let light = value(path, .light).flatMap(extract) else {
            error(value(path, .light) == nil ? "token-missing" : "token-type", path.description, "expected \(kind)")
            return nil
        }
        guard let dark = value(path, .dark).flatMap(extract), dark == light else {
            error("mode-dependent-value", path.description, "\(kind) differs between light and dark; the theme model holds one value")
            return nil
        }
        return light
    }

    mutating func color(_ path: TokenPath) -> String? {
        guard let id = resourceID(path.description, prefix: "color") else { return nil }
        if colors[id] != nil { return id }
        guard let light = tokens[.light]?.color(path), let dark = tokens[.dark]?.color(path) else {
            error("token-missing", path.description, "expected a color in light and dark")
            return nil
        }
        guard light.alpha == 1, dark.alpha == 1 else {
            error("color-alpha", path.description, "the theme model holds opaque colors")
            return nil
        }
        colors[id] = ThemeColor(id: id, label: path.description, light: Self.hex(light), dark: Self.hex(dark))
        return id
    }

    mutating func spacing(_ path: TokenPath) -> String? {
        guard let id = resourceID(path.description, prefix: "scale"),
              let px = modeInvariant(path, { if case .dimension(let v) = $0 { v } else { nil } }, kind: "dimension")
        else { return nil }
        scales[id] = ThemeScale(id: id, label: path.description, kind: .spacing, value: px / sheet.targets.css.pxPerRem, unit: .rem)
        return id
    }

    static func hex(_ color: RGBColor) -> String {
        "#" + [color.red, color.green, color.blue]
            .map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    static func weight(_ value: Int) -> StyleFontWeight? {
        switch value {
        case 400: .normal
        case 500: .medium
        case 600: .semibold
        case 700: .bold
        default: nil
        }
    }

    /// The first set value along the inheritance chain, with the style that set it.
    func lookup<V>(_ chain: [(String, StyleDefinition)], _ field: (StyleDefinition) -> StyleField<V>) -> (V, String)? {
        for (name, style) in chain {
            switch field(style) {
            case .inherit: continue
            case .remove: return nil
            case .value(let value): return (value, name)
            }
        }
        return nil
    }

    mutating func chain(_ name: String) -> [(String, StyleDefinition)]? {
        var result: [(String, StyleDefinition)] = []
        var current: String? = name
        while let next = current {
            guard let style = sheet.styles[next] else {
                error("style-missing", next, "the style is not defined")
                return nil
            }
            if result.contains(where: { $0.0 == next }) {
                error("style-cycle", name, (result.map(\.0) + [next]).joined(separator: " → "))
                return nil
            }
            result.append((next, style))
            current = style.inherits
        }
        return result
    }

    mutating func build(catalog: TileCatalog) throws {
        let catalogDigest = TileCatalogDigest.digest(catalog)
        if let paper = color(sheet.paper.background) {
            styles.append(ThemeRoleStyle(role: .paper, foregroundRef: paper))
        }
        for (roleID, styleName) in sheet.assignments.sorted(by: { $0.key < $1.key }) {
            guard let role = DocumentStyleRole(rawValue: roleID) else {
                error("role-unknown", roleID, "not a role of the document profile")
                continue
            }
            guard role != .paper else {
                error("role-reserved", roleID, "paper is styled by `paper.background`")
                continue
            }
            guard let chain = chain(styleName) else { continue }
            var out = ThemeRoleStyle(role: role)
            var resolution = RoleResolution(role: roleID, chain: chain.map(\.0), properties: [:])
            let allowed = role.properties
            func permit(_ property: String, _ needs: [DocumentStyleProperty], _ subject: String) -> Bool {
                guard needs.allSatisfy(allowed.contains) else {
                    diagnostics.append(StyleDiagnostic(
                        .warning, "property-not-allowed", subject: roleID,
                        "style `\(subject)` sets \(property), which \(roleID) does not accept; it is left out"))
                    return false
                }
                return true
            }

            if let (path, by) = lookup(chain, \.typography), permit("typography", [.size], by),
               let style = modeInvariant(path, { if case .typography(let t) = $0 { t } else { nil } }, kind: "typography"),
               let sizeID = resourceID(path.description, prefix: "scale")
            {
                let rem = style.fontSize / sheet.targets.css.pxPerRem
                scales[sizeID] = ThemeScale(id: sizeID, label: path.description, kind: .typeSize, value: rem, unit: .rem)
                out.sizeRef = sizeID
                if allowed.contains(.leading), let leadingID = resourceID(path.description, prefix: "scale", suffix: "-leading") {
                    scales[leadingID] = ThemeScale(id: leadingID, label: "\(path) line height", kind: .leading, value: style.lineHeight)
                    out.layout = SemanticLayoutBindings(leadingRef: leadingID)
                }
                if allowed.contains(.weight) {
                    if let weight = Self.weight(style.fontWeight) {
                        out.text = SemanticTextOverrides(weight: weight)
                    } else {
                        diagnostics.append(StyleDiagnostic(
                            .warning, "weight-unsupported", subject: path.description,
                            "weight \(style.fontWeight) has no theme weight; the role default is used"))
                    }
                }
                if style.letterSpacing != 0 {
                    diagnostics.append(StyleDiagnostic(
                        .warning, "letter-spacing-unsupported", subject: path.description, target: "theme",
                        "letter spacing \(style.letterSpacing) px is not carried by the theme model"))
                }
                resolution.properties["typography"] = RolePropertySource(style: by, source: path.description)

                // The token's family name must name the bound face, or nothing is bound.
                if let (selector, _) = lookup(chain, \.font), let binding = resources.fonts[selector],
                   binding.familyName != style.fontFamily {
                    error("family-mismatch", path.description,
                          "token family “\(style.fontFamily)” does not match bound face “\(binding.familyName)” of \(selector)")
                }
            }

            if let (selector, by) = lookup(chain, \.font), permit("font", [.font], by) {
                if let binding = resources.fonts[selector], let id = resourceID(selector, prefix: "font") {
                    fonts[id] = ThemeFont(id: id, label: selector, family: binding.familyName, fallback: binding.generic)
                    out.fontRef = id
                    fontUses.append(FontUse(role: role, selector: selector, binding: binding))
                    resolution.properties["font"] = RolePropertySource(style: by, source: selector)
                } else if resources.fonts[selector] == nil {
                    error("font-binding-missing", selector, "no font binding; a family name alone binds no file")
                }
            }

            if let (path, by) = lookup(chain, \.foreground), permit("foreground", [.foreground], by), let id = color(path) {
                out.foregroundRef = id
                resolution.properties["foreground"] = RolePropertySource(style: by, source: path.description)
            }

            for (field, name, keyPath) in [
                (\StyleDefinition.spaceBefore, "spaceBefore", \SemanticLayoutBindings.before),
                (\StyleDefinition.spaceAfter, "spaceAfter", \SemanticLayoutBindings.after),
            ] {
                guard let (path, by) = lookup(chain, { $0[keyPath: field] }),
                      permit(name, [name == "spaceBefore" ? .before : .after], by), let id = spacing(path) else { continue }
                var layout = out.layout ?? SemanticLayoutBindings()
                layout[keyPath: keyPath] = .token(id)
                out.layout = layout
                resolution.properties[name] = RolePropertySource(style: by, source: path.description)
            }

            if let (name, by) = lookup(chain, \.surface), permit("surface", [.surface], by) {
                if let paint = resources.paints[name] {
                    if let use = tile(role: role, name: name, paint: paint, catalog: catalog, digest: catalogDigest),
                       let id = resourceID(name, prefix: "surface") {
                        // The theme model holds the tile's background; targets that draw tiles add the paint.
                        let bg = use.fills.mapValues { (try? $0.colors[.background]?.hex()) ?? nil }
                        if let light = bg[.light] ?? nil, let dark = bg[.dark] ?? nil {
                            surfaces[id] = ThemeSurface(id: id, label: name, light: light, dark: dark)
                            out.surfaceRef = id
                        }
                        tileUses.append(use)
                        resolution.properties["surface"] = RolePropertySource(style: by, source: name)
                    }
                } else {
                    error("paint-binding-missing", name, "no paint binding")
                }
            }
            styles.append(out)
            roles.append(resolution)
        }
        guard styles.contains(where: { $0.role == .body }) else {
            error("role-required", "body", "the document profile requires a body style")
            return
        }
    }

    mutating func tile(role: DocumentStyleRole, name: String, paint: PaintBinding, catalog: TileCatalog, digest: String)
        -> TileUse?
    {
        guard paint.kind == "tile", paint.catalog == "swift-color/paint" else {
            error("paint-kind", name, "only swift-color/paint tiles are supported in this profile")
            return nil
        }
        if paint.catalogDigest != digest {
            diagnostics.append(StyleDiagnostic(
                .warning, "catalog-changed", subject: name,
                "bound with catalog \(paint.catalogDigest.prefix(12)), loaded \(digest.prefix(12)); geometry may differ"))
        }
        guard let pattern = try? catalog.pattern(paint.pattern) else {
            error("tile-unknown", name, "\(paint.pattern) is not in the catalog")
            return nil
        }
        if pattern.key != paint.key {
            error("tile-key-mismatch", name, "\(paint.pattern) is \(pattern.key), the binding says \(paint.key)")
        }
        let names = ["background", "primary", "secondary", "tertiary"]
        guard let cell = modeInvariant(paint.cell, { if case .dimension(let v) = $0 { v } else { nil } }, kind: "dimension"),
              cell > 0 else { return nil }
        var fills: [ThemeMode: TileFill] = [:]
        for mode in ThemeMode.allCases {
            var colors: [TileChannel: Color] = [:]
            for channel in pattern.channels {
                guard let path = paint.channels[names[channel.rawValue]] else {
                    error("tile-channel-missing", name, "\(pattern.id) needs channel \(names[channel.rawValue])")
                    return nil
                }
                guard let color = tokens[mode]?.color(path) else {
                    error("token-missing", path.description, "expected a color for channel \(names[channel.rawValue])")
                    return nil
                }
                guard color.alpha == 1 else {
                    error("tile-channel-alpha", path.description, "tile channels are opaque")
                    return nil
                }
                colors[channel] = Color(color)
            }
            for extra in paint.channels.keys.sorted() where !pattern.channels.map({ names[$0.rawValue] }).contains(extra) {
                diagnostics.append(StyleDiagnostic(
                    .note, "tile-channel-unused", subject: name, "\(pattern.id) does not use channel \(extra)"))
            }
            fills[mode] = TileFill(
                pattern: pattern.id, colors: colors, cellWidth: cell, phaseX: paint.phaseX ?? 0, phaseY: paint.phaseY ?? 0,
                rotation: paint.rotation ?? 0)
        }
        return TileUse(role: role, binding: name, paint: paint, pattern: pattern, fills: fills)
    }

    func theme() -> StyleTheme {
        // A stable ID from the project name keeps the style identity reproducible.
        let digest = Array(SHA256Digest.hex(of: Data("swift-styles/\(sheet.name)".utf8)))
        var uuid = String(digest[0..<32])
        for index in [20, 16, 12, 8] { uuid.insert("-", at: uuid.index(uuid.startIndex, offsetBy: index)) }
        let order = DocumentStyleRole.allCases
        return StyleTheme(
            id: UUID(uuidString: uuid)!, origin: .personal, name: sheet.name, summary: "Generated from \(sheet.profile)",
            category: "Generated",
            fonts: fonts.values.sorted { $0.id < $1.id }, colors: colors.values.sorted { $0.id < $1.id },
            surfaces: surfaces.values.sorted { $0.id < $1.id }, scales: scales.values.sorted { $0.id < $1.id },
            styles: styles.sorted { order.firstIndex(of: $0.role)! < order.firstIndex(of: $1.role)! })
    }
}
