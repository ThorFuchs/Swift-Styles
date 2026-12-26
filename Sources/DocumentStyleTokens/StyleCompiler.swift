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

/// The face one role needs at its resolved weight and slant, and the bound face that provides it.
public struct FaceUse: Equatable, Sendable {
    public var role: DocumentStyleRole
    public var familyName: String
    public var weight: Int
    public var italic: Bool
    /// The selector and binding of the matching face, or `nil` when no bound face matches.
    public var selector: String?
    public var binding: FontResourceBinding?
}

/// A tile surface one role uses, ready for a target.
public struct TileUse: Equatable, Sendable {
    public var role: DocumentStyleRole
    public var binding: String
    public var paint: PaintBinding
    public var pattern: TilePattern
    /// The fill per mode, in CSS pixels.
    public var fills: [ThemeMode: TileFill]
    /// The binding's fallback color per mode, as `#RRGGBB`.
    public var fallbackColors: [ThemeMode: String]?
    /// Whether the loaded geometry has the binding's ``PaintBinding/catalogDigest``.
    public var geometryMatches: Bool
    /// The catalog file check: `exact`, `changed`, `unverifiable` (file not found) or `unbound` (no digest).
    public var catalogFile: String
}

/// The tile catalog file Swift-Color ships, located next to the running program.
private final class BundleAnchor {}

public enum PaintCatalogFile {
    public static let name = "tile-catalog.rhoe-v2.json"

    /// SHA-256 of the bundled catalog file, or `nil` when the resource bundle is not found.
    /// Reads only local files; there is no fallback to a download.
    public static func bundledSHA256() -> String? {
        // The same places SwiftPM's resource accessor looks: next to the main bundle and next to the
        // bundle holding this module's code (an `.xctest` bundle under XCTest on macOS). The loaded
        // bundles come last; they change once Paint first opens its own resources.
        let code = Bundle(for: BundleAnchor.self)
        var directories: [URL] = [Bundle.main.bundleURL, code.bundleURL, code.bundleURL.deletingLastPathComponent()]
        if let resources = Bundle.main.resourceURL { directories.append(resources) }
        if let resources = code.resourceURL { directories.append(resources) }
        if let executable = Bundle.main.executableURL { directories.append(executable.deletingLastPathComponent()) }
        directories += Bundle.allBundles.map { $0.bundleURL.deletingLastPathComponent() }
        for directory in directories {
            for bundle in ["Swift-Color_Paint.bundle", "Swift-Color_Paint.bundle/Contents/Resources",
                           "Swift-Color_Paint.resources"] {
                let url = directory.appendingPathComponent(bundle).appendingPathComponent("Patterns/\(name)")
                if let data = try? Data(contentsOf: url) { return SHA256Digest.hex(of: data) }
            }
        }
        return nil
    }
}

/// What a theme generated from a style project is called and known by.
public struct StyleThemeIdentity: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var category: String
    public var basedOn: ThemeBasedOn?

    public init(id: UUID, name: String, summary: String = "", category: String = "", basedOn: ThemeBasedOn? = nil) {
        self.id = id
        self.name = name
        self.summary = summary
        self.category = category
        self.basedOn = basedOn
    }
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
    /// Roles that name a bound font explicitly.
    public var fonts: [FontUse]
    /// Every bound face by family name, by selector: the named binding and its alternates.
    public var families: [String: [String: FontResourceBinding]]
    /// The face every text role needs, resolved against `families`.
    public var faces: [FaceUse]
    public var tiles: [TileUse]
    public var diagnostics: [StyleDiagnostic]
}

extension CompiledStyleProject {
    /// Compiles the three source documents. `overrides` are document deviations applied after
    /// the role assignments, in DocumentStyles' own override rules.
    public static func compile(
        resolver: DTCGResolver, resources: StyleResourceBindings, sheet: StyleSheetDocument,
        overrides: DocumentStyleOverrides = .init(), revision: Int = 0, catalog: TileCatalog? = nil,
        catalogFileSHA256: String? = PaintCatalogFile.bundledSHA256(), identity: StyleThemeIdentity? = nil
    ) throws -> CompiledStyleProject {
        guard [StyleSheetDocument.format, StyleSheetDocument.extendedFormat].contains(sheet.format) else {
            throw StyleCompileError.invalidFormat(sheet.format)
        }
        guard resources.format == StyleResourceBindings.format else {
            throw StyleCompileError.invalidFormat(resources.format)
        }
        var compiler = Compiler(sheet: sheet, resources: resources)
        compiler.catalogFileSHA256 = catalogFileSHA256
        try compiler.resolveModes(resolver)
        compiler.readSource(resolver)
        try compiler.build(catalog: catalog ?? TileCatalog.bundled())
        let diagnostics = compiler.diagnostics
        if diagnostics.contains(where: { $0.severity == .error }) { throw StyleCompileError.failed(diagnostics) }
        var theme = compiler.theme()
        theme.revision = revision
        if let identity {
            theme.id = identity.id
            theme.name = identity.name
            theme.summary = identity.summary
            theme.category = identity.category
            theme.basedOn = identity.basedOn
        }
        let resolved: ResolvedTheme
        do {
            resolved = try ResolvedTheme(theme, overrides: overrides)
        } catch {
            throw StyleCompileError.failed(
                diagnostics + [StyleDiagnostic(.error, "theme-invalid", subject: sheet.name, target: "theme", "\(error)")])
        }
        let faces = Self.faceUses(resolved, families: compiler.families)
        let findings = diagnostics + Self.resolvedFindings(resolved, faces: faces, compiler: compiler)
        return CompiledStyleProject(
            name: sheet.name, profile: sheet.profile, sheet: sheet, resources: resources, tokens: compiler.tokens,
            theme: theme, resolved: resolved, roles: compiler.roles, fonts: compiler.fontUses,
            families: compiler.families, faces: faces,
            tiles: compiler.tileUses, diagnostics: findings.sorted { ($0.subject, $0.code) < ($1.subject, $1.code) })
    }
}

extension CompiledStyleProject {
    /// The weight a role draws its text with. Both projectors bold the header cell when the
    /// theme sets no weight, and `bolder` on 400 text is 700.
    static func weight(of style: ResolvedRoleStyle) -> Int {
        switch style.text.weight ?? (style.role == .tableHeader ? .bold : .normal) {
        case .normal: 400
        case .medium: 500
        case .semibold: 600
        case .bold, .bolder: 700
        }
    }

    /// One face use for every role that sets text in a bound family.
    fileprivate static func faceUses(_ resolved: ResolvedTheme, families: [String: [String: FontResourceBinding]]) -> [FaceUse] {
        let light = resolved.light
        let body = light.style(for: .body)
        var result: [FaceUse] = []
        for style in light.styles {
            let role = style.role
            // Math faces belong to the math provider, not to the text family.
            guard role.properties.contains(.font) || role.properties.contains(.weight) || role == .strikethrough,
                  role != .inlineMath, role != .displayMath else {
                continue
            }
            guard let family = (style.font ?? body.font)?.family, let faces = families[family] else { continue }
            let weight = Self.weight(of: style)
            let italic = style.text.slant == .italic
            let match = faces.sorted { $0.key < $1.key }.first {
                $0.value.weight == weight && ($0.value.style == "italic") == italic
            }
            result.append(FaceUse(role: role, familyName: family, weight: weight, italic: italic,
                                  selector: match?.key, binding: match?.value))
        }
        return result
    }

    /// Findings that need the resolved theme: faces that are not bound, and text over tiles.
    fileprivate static func resolvedFindings(_ resolved: ResolvedTheme, faces: [FaceUse], compiler: Compiler) -> [StyleDiagnostic] {
        var result: [StyleDiagnostic] = []
        var missing: [String: [String]] = [:]
        for use in faces where use.binding == nil {
            missing["\(use.familyName) \(use.weight)\(use.italic ? " italic" : "")", default: []].append(use.role.rawValue)
        }
        for (face, roles) in missing.sorted(by: { $0.key < $1.key }) {
            result.append(StyleDiagnostic(
                .warning, "face-weight-missing", subject: face,
                "no bound face for \(roles.joined(separator: ", ")); browsers synthesize it, Typst uses the nearest bound face, strict export refuses"))
        }
        for contrast in tileContrast(resolved, tiles: compiler.tileUses) where contrast.ratio < 4.5 {
            result.append(StyleDiagnostic(
                .warning, "tile-low-contrast", subject: contrast.use.binding,
                "\(contrast.mode.rawValue): text \(contrast.text) over \(contrast.use.pattern.key) reaches \(String(format: "%.2f", contrast.ratio)):1 on channel \(contrast.channel)"))
        }
        return result
    }

    /// The lowest WCAG contrast between a tile row's text and any of the tile's channels, per mode.
    public static func tileContrast(_ resolved: ResolvedTheme, tiles: [TileUse])
        -> [(use: TileUse, mode: ThemeMode, text: String, channel: String, ratio: Double)]
    {
        let names = ["background", "primary", "secondary", "tertiary"]
        var result: [(use: TileUse, mode: ThemeMode, text: String, channel: String, ratio: Double)] = []
        for use in tiles {
            for mode in ThemeMode.allCases {
                let resolvedMode = resolved.mode(mode)
                let text = (resolvedMode.style(for: .tableHeader).foreground ?? resolvedMode.style(for: .body).foreground
                    ?? resolvedMode.ink).hex
                let ratios: [(String, Double)] = use.pattern.channels.compactMap { channel in
                    guard let hex = try? use.fills[mode]?.colors[channel]?.hex(),
                          let ratio = ThemeHex.contrast(text, hex.uppercased()) else { return nil }
                    return (names[channel.rawValue], ratio)
                }
                if let worst = ratios.min(by: { $0.1 < $1.1 }) {
                    result.append((use, mode, text, worst.0, worst.1))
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
    var catalogFileSHA256: String?
    var styles: [ThemeRoleStyle] = []
    var roles: [RoleResolution] = []
    var fontUses: [FontUse] = []
    var families: [String: [String: FontResourceBinding]] = [:]
    var tileUses: [TileUse] = []
    var palettes: [String: ThemePalette] = [:]
    /// The tokens as written, for their units and descriptions.
    var source: StudioTokens?

    init(sheet: StyleSheetDocument, resources: StyleResourceBindings) {
        self.sheet = sheet
        self.resources = resources
    }

    mutating func error(_ code: String, _ subject: String, _ detail: String) {
        diagnostics.append(StyleDiagnostic(.error, code, subject: subject, detail))
    }

    /// The named face and its explicit alternates form the family's bound faces.
    mutating func registerFamily(_ selector: String, _ binding: FontResourceBinding) {
        var faces = families[binding.familyName] ?? [:]
        faces[selector] = binding
        for alternate in binding.alternates ?? [] {
            guard let other = resources.fonts[alternate] else {
                error("font-binding-missing", alternate, "alternate of \(selector) has no binding")
                continue
            }
            guard other.familyName == binding.familyName else {
                error("alternate-family-mismatch", alternate,
                      "“\(other.familyName)” is not the family “\(binding.familyName)” of \(selector)")
                continue
            }
            faces[alternate] = other
        }
        // Two selectors may share one file.
        let files = Dictionary(grouping: faces.values) { "\($0.weight) \($0.style)" }
        if files.values.contains(where: { Set($0.map { "\($0.sha256.lowercased())#\($0.faceIndex)" }).count > 1 }) {
            error("face-ambiguous", binding.familyName, "two bound faces have the same weight and style")
        }
        families[binding.familyName] = faces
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
            // `rem` dimensions use the profile's own base, the same one the CSS target writes.
            tokens[mode] = try resolver.resolveStrict(context: [axis: name], pxPerRem: sheet.targets.css.pxPerRem)
        }
    }

    /// Reads units and descriptions, which the resolved values no longer have.
    mutating func readSource(_ resolver: DTCGResolver) {
        guard sheet.targets.css.units == "source" || sheet.library != nil else { return }
        source = StudioTokens(StyleProjectSources(resolver: resolver.document, resources: .null, styles: .null))
    }

    func label(_ path: TokenPath) -> String {
        guard sheet.library != nil, let text = source?[path]?.summary, !text.isEmpty else { return path.description }
        return String(text.prefix(60))
    }

    /// A length in the unit the theme keeps: rem, or with `units` set to `source` that of the token.
    func length(_ px: Double, _ path: TokenPath) -> (value: Double, unit: ThemeScaleUnit) {
        let rem = (px / sheet.targets.css.pxPerRem, ThemeScaleUnit.rem)
        guard sheet.targets.css.units == "source" else { return rem }
        var current = path
        for _ in 0..<32 {
            guard let slot = source?[current]?.slots[.light] else { break }
            if let next = slot.alias {
                current = next
            } else {
                return slot.value["unit"]?.stringValue == "rem" ? rem : (px, .px)
            }
        }
        return (px, .px)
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
        colors[id] = ThemeColor(id: id, label: label(path), light: Self.hex(light), dark: Self.hex(dark))
        return id
    }

    mutating func spacing(_ path: TokenPath) -> String? {
        guard let id = resourceID(path.description, prefix: "scale"),
              let px = modeInvariant(path, { if case .dimension(let v) = $0 { v } else { nil } }, kind: "dimension")
        else { return nil }
        let length = length(px, path)
        scales[id] = ThemeScale(id: id, label: label(path), kind: .spacing, value: length.value, unit: length.unit)
        return id
    }

    mutating func size(_ path: TokenPath, kind: ThemeScaleKind) -> String? {
        guard let id = resourceID(path.description, prefix: "scale"),
              let px = modeInvariant(path, { if case .dimension(let v) = $0 { v } else { nil } }, kind: "dimension")
        else { return nil }
        let length = length(px, path)
        scales[id] = ThemeScale(id: id, label: label(path), kind: kind, value: length.value, unit: length.unit)
        return id
    }

    mutating func leading(_ path: TokenPath) -> String? {
        guard let id = resourceID(path.description, prefix: "scale"),
              let value = modeInvariant(path, { if case .number(let v) = $0 { v } else { nil } }, kind: "number")
        else { return nil }
        scales[id] = ThemeScale(id: id, label: label(path), kind: .leading, value: value)
        return id
    }

    /// A font with a file. It keeps the label of the family whose place it takes.
    mutating func bound(_ selector: String, _ binding: FontResourceBinding) -> String? {
        guard let id = resourceID(selector, prefix: "font") else { return nil }
        fonts[id] = ThemeFont(id: id, label: resources.families[selector]?.label ?? selector, family: binding.familyName,
                              fallback: binding.generic)
        return id
    }

    mutating func family(_ selector: String, _ binding: FontFamilyBinding) -> String? {
        guard let id = resourceID(selector, prefix: "font") else { return nil }
        var family = binding.family
        if let token = binding.token {
            family = modeInvariant(token, { if case .fontFamily(let name) = $0 { name } else { nil } }, kind: "fontFamily")
        }
        guard let family else {
            if binding.token == nil { error("font-binding-missing", selector, "names neither a token nor a family") }
            return nil
        }
        fonts[id] = ThemeFont(id: id, label: binding.label ?? selector, family: family, fallback: binding.generic)
        return id
    }

    /// The opaque colors of a token in light and dark.
    mutating func pair(_ path: TokenPath) -> (light: String, dark: String)? {
        guard let light = tokens[.light]?.color(path), let dark = tokens[.dark]?.color(path) else {
            error("token-missing", path.description, "expected a color in light and dark")
            return nil
        }
        guard light.alpha == 1, dark.alpha == 1 else {
            error("color-alpha", path.description, "the theme model holds opaque colors")
            return nil
        }
        return (Self.hex(light), Self.hex(dark))
    }

    mutating func fill(_ selector: String, _ binding: FillBinding) -> String? {
        guard let id = resourceID(selector, prefix: "surface"), let first = pair(binding.color),
              let second = binding.secondary == nil ? first : pair(binding.secondary!) else { return nil }
        surfaces[id] = ThemeSurface(
            id: id, label: binding.label ?? selector, light: first.light, lightSecondary: second.light, dark: first.dark,
            darkSecondary: second.dark)
        return id
    }

    mutating func palette(_ selector: String) -> String? {
        guard let binding = resources.palettes[selector] else {
            error("palette-missing", selector, "no palette has this name")
            return nil
        }
        guard let id = resourceID(selector, prefix: "palette") else { return nil }
        let pairs = binding.colors.compactMap { pair($0) }
        guard pairs.count == binding.colors.count else { return nil }
        palettes[id] = ThemePalette(id: id, label: binding.label ?? selector, light: pairs.map(\.light), dark: pairs.map(\.dark))
        return id
    }

    /// Adds what the library lists and no style has added yet.
    mutating func buildLibrary() {
        guard let library = sheet.library else { return }
        for path in library.colors { _ = color(path) }
        for path in library.sizes { _ = size(path, kind: .typeSize) }
        for path in library.spacings { _ = spacing(path) }
        for path in library.leadings { _ = leading(path) }
        for path in library.measures { _ = size(path, kind: .measure) }
        for name in library.fonts {
            // A bound file comes before a family name, as in the roles.
            if let binding = resources.fonts[name] {
                _ = bound(name, binding)
            } else if let family = resources.families[name] {
                _ = self.family(name, family)
            } else {
                error("font-binding-missing", name, "no font has this name")
            }
        }
        for name in library.surfaces {
            if let fill = resources.fills[name] {
                _ = self.fill(name, fill)
            } else if resources.paints[name] == nil {
                error("paint-binding-missing", name, "no surface has this name")
            }
        }
        for name in library.palettes { _ = palette(name) }
    }

    /// A length of a box, which may be zero. The theme model writes zero without a scale step.
    mutating func binding(_ path: TokenPath) -> StyleSpacingBinding? {
        if value(path, .light) == .dimension(0), value(path, .dark) == .dimension(0) { return .zero }
        return spacing(path).map(StyleSpacingBinding.token)
    }

    /// A border token as a scale step for its width and a color, both named after the token.
    mutating func border(_ path: TokenPath) -> StyleBorderBinding? {
        if let binding = resources.borders[path.description] {
            guard let width = self.binding(binding.width) else { return nil }
            guard case .token(let widthID) = width else { return .zero }
            guard let colorID = color(binding.color) else { return nil }
            return .line(width: widthID, color: colorID, style: binding.style)
        }
        guard let line = modeInvariant(path, { value -> BorderLine? in
            if case .border(let border) = value { BorderLine(width: border.width, style: border.style) } else { nil }
        }, kind: "border width and style") else { return nil }
        guard line.width > 0 else { return .zero }
        guard let light = tokens[.light]?.border(path)?.color, let dark = tokens[.dark]?.border(path)?.color,
              let widthID = resourceID(path.description, prefix: "scale", suffix: "-border"),
              let colorID = resourceID(path.description, prefix: "color", suffix: "-border") else { return nil }
        guard light.alpha == 1, dark.alpha == 1 else {
            error("color-alpha", path.description, "the theme model holds opaque colors")
            return nil
        }
        scales[widthID] = ThemeScale(
            id: widthID, label: "\(path) width", kind: .spacing, value: line.width / sheet.targets.css.pxPerRem, unit: .rem)
        colors[colorID] = ThemeColor(id: colorID, label: "\(path) color", light: Self.hex(light), dark: Self.hex(dark))
        let style: StyleBorderStyle = switch line.style {
        case .solid: .solid
        case .dashed: .dashed
        case .dotted: .dotted
        }
        return .line(width: widthID, color: colorID, style: style)
    }

    private struct BorderLine: Equatable {
        var width: Double
        var style: StrokeStyle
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
                // The sides of a diagram part can't differ, so only `border` applies.
                let isSide = property.hasPrefix("border") && property != "border"
                guard needs.allSatisfy(allowed.contains), !(role.isDiagramPart && isSide) else {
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

            // Single properties win over the parts of `typography`.
            if let (path, by) = lookup(chain, \.size), permit("size", [.size], by), let id = size(path, kind: .typeSize) {
                out.sizeRef = id
                resolution.properties["size"] = RolePropertySource(style: by, source: path.description)
            }
            func set<V: RawRepresentable<String>>(
                _ field: KeyPath<StyleDefinition, StyleField<V>>, _ name: String, _ need: DocumentStyleProperty,
                _ apply: (V) -> Void
            ) {
                guard let (value, by) = lookup(chain, { $0[keyPath: field] }), permit(name, [need], by) else { return }
                apply(value)
                resolution.properties[name] = RolePropertySource(style: by, source: value.rawValue)
            }
            var text = out.text ?? SemanticTextOverrides()
            set(\.weight, "weight", .weight) { text.weight = $0 }
            set(\.slant, "slant", .slant) { text.slant = $0 }
            set(\.decoration, "decoration", .decoration) { text.decoration = $0 }
            if !text.properties.isEmpty { out.text = text }
            var extra = out.layout ?? SemanticLayoutBindings()
            set(\.alignment, "alignment", .alignment) { extra.alignment = $0 }
            set(\.markerPosition, "markerPosition", .markerPosition) { extra.markerPosition = $0 }
            set(\.marker, "marker", .markerKind) { out.marker = $0 }
            if let marker = out.marker, !marker.isAllowed(for: role) {
                out.marker = nil
                resolution.properties["marker"] = nil
                diagnostics.append(StyleDiagnostic(
                    .warning, "property-not-allowed", subject: roleID, "\(marker.rawValue) is no marker of \(roleID); it is left out"))
            }
            if let (path, by) = lookup(chain, \.leading), permit("leading", [.leading], by), let id = leading(path) {
                extra.leadingRef = id
                resolution.properties["leading"] = RolePropertySource(style: by, source: path.description)
            }
            if let (path, by) = lookup(chain, \.measure), permit("measure", [.measure], by), let id = size(path, kind: .measure) {
                extra.measureRef = id
                resolution.properties["measure"] = RolePropertySource(style: by, source: path.description)
            }
            for (field, name, need, keyPath) in [
                (\StyleDefinition.firstLineIndent, "firstLineIndent", DocumentStyleProperty.firstLineIndent,
                 \SemanticLayoutBindings.firstLineIndent),
                (\StyleDefinition.indent, "indent", .indent, \SemanticLayoutBindings.indent),
                (\StyleDefinition.itemSpacing, "itemSpacing", .itemSpacing, \SemanticLayoutBindings.itemSpacing),
            ] {
                guard let (path, by) = lookup(chain, { $0[keyPath: field] }), permit(name, [need], by),
                      let binding = binding(path) else { continue }
                extra[keyPath: keyPath] = binding
                resolution.properties[name] = RolePropertySource(style: by, source: path.description)
            }
            if !extra.properties.isEmpty { out.layout = extra }
            if let (name, by) = lookup(chain, \.palette), permit("palette", [.palette], by), let id = palette(name) {
                out.paletteRef = id
                resolution.properties["palette"] = RolePropertySource(style: by, source: name)
            }

            if let (selector, by) = lookup(chain, \.font), permit("font", [.font], by) {
                if resources.fonts[selector] == nil, let family = resources.families[selector] {
                    if let id = self.family(selector, family) {
                        out.fontRef = id
                        resolution.properties["font"] = RolePropertySource(style: by, source: selector)
                    }
                } else if let binding = resources.fonts[selector], let id = bound(selector, binding) {
                    out.fontRef = id
                    fontUses.append(FontUse(role: role, selector: selector, binding: binding))
                    registerFamily(selector, binding)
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
                      permit(name, [name == "spaceBefore" ? .before : .after], by), let binding = binding(path) else { continue }
                var layout = out.layout ?? SemanticLayoutBindings()
                layout[keyPath: keyPath] = binding
                out.layout = layout
                resolution.properties[name] = RolePropertySource(style: by, source: path.description)
            }

            var box = SemanticBoxBindings()
            for (field, name, needs, keyPath) in [
                (\StyleDefinition.paddingBlock, "paddingBlock", DocumentStyleProperty.padding,
                 \SemanticBoxBindings.paddingBlock),
                (\StyleDefinition.paddingInline, "paddingInline", .padding, \SemanticBoxBindings.paddingInline),
                (\StyleDefinition.radius, "radius", .radius, \SemanticBoxBindings.radius),
            ] {
                guard let (path, by) = lookup(chain, { $0[keyPath: field] }), permit(name, [needs], by),
                      let binding = binding(path) else { continue }
                box[keyPath: keyPath] = binding
                resolution.properties[name] = RolePropertySource(style: by, source: path.description)
            }
            // `border` fills the sides; a side's own token, from any style in the chain, replaces it.
            let sides: [WritableKeyPath<SemanticBoxBindings, StyleBorderBinding?>] = [
                \.borderTop, \.borderEnd, \.borderBottom, \.borderStart,
            ]
            for (field, name, targets) in [
                (\StyleDefinition.border, "border", sides), (\StyleDefinition.borderTop, "borderTop", [sides[0]]),
                (\StyleDefinition.borderEnd, "borderEnd", [sides[1]]),
                (\StyleDefinition.borderBottom, "borderBottom", [sides[2]]),
                (\StyleDefinition.borderStart, "borderStart", [sides[3]]),
            ] {
                guard let (path, by) = lookup(chain, { $0[keyPath: field] }), permit(name, [.border], by),
                      let binding = border(path) else { continue }
                for side in targets { box[keyPath: side] = binding }
                resolution.properties[name] = RolePropertySource(style: by, source: path.description)
            }
            if !box.properties.isEmpty { out.box = box }

            if let (name, by) = lookup(chain, \.surface), permit("surface", [.surface], by) {
                if let paint = resources.paints[name] {
                    if let use = tile(role: role, name: name, paint: paint, catalog: catalog, digest: catalogDigest),
                       let id = resourceID(name, prefix: "surface") {
                        // The theme model holds the fallback color, or else the tile's background; targets that
                        // draw tiles add the paint.
                        let bg = use.fallbackColors?.mapValues { Optional($0) }
                            ?? use.fills.mapValues { (try? $0.colors[.background]?.hex()) ?? nil }
                        if let light = bg[.light] ?? nil, let dark = bg[.dark] ?? nil {
                            surfaces[id] = ThemeSurface(id: id, label: name, light: light, dark: dark)
                            out.surfaceRef = id
                        }
                        tileUses.append(use)
                        resolution.properties["surface"] = RolePropertySource(style: by, source: name)
                    }
                } else if let fill = resources.fills[name] {
                    if let id = self.fill(name, fill) {
                        out.surfaceRef = id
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
        buildLibrary()
        // The theme needs a color named `ink`, the default for text. When no used token has that name,
        // for example after the body got another color, it is the body's color.
        if colors["color/ink"] == nil, let body = styles.first(where: { $0.role == .body })?.foregroundRef,
           let color = colors[body] {
            colors["color/ink"] = ThemeColor(id: "color/ink", label: color.label, light: color.light, dark: color.dark)
        }
    }

    mutating func tile(role: DocumentStyleRole, name: String, paint: PaintBinding, catalog: TileCatalog, digest: String)
        -> TileUse?
    {
        guard paint.kind == "tile", paint.catalog == "swift-color/paint" else {
            error("paint-kind", name, "only swift-color/paint tiles are supported in this profile")
            return nil
        }
        let catalogFile: String
        switch (paint.catalogSHA256, catalogFileSHA256) {
        case (nil, _): catalogFile = "unbound"
        case (_, nil): catalogFile = "unverifiable"
        case (let bound?, let loaded?):
            catalogFile = bound.lowercased() == loaded ? "exact" : "changed"
            if catalogFile == "changed" {
                diagnostics.append(StyleDiagnostic(
                    .warning, "catalog-file-changed", subject: name,
                    "bound to catalog file \(bound.prefix(12)), the program ships \(loaded.prefix(12))"))
            }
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
        var height = cell
        if let path = paint.cellHeight {
            guard let value = modeInvariant(path, { if case .dimension(let v) = $0 { v } else { nil } }, kind: "dimension"),
                  value > 0 else { return nil }
            height = value
        }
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
                pattern: pattern.id, colors: colors, cellWidth: cell, cellHeight: height, anchorX: paint.anchorX ?? 0,
                anchorY: paint.anchorY ?? 0, phaseX: paint.phaseX ?? 0, phaseY: paint.phaseY ?? 0,
                rotation: paint.rotation ?? 0)
        }
        var fallbackColors: [ThemeMode: String]?
        if let path = paint.fallback {
            var colors: [ThemeMode: String] = [:]
            for mode in ThemeMode.allCases {
                guard let color = tokens[mode]?.color(path), color.alpha == 1 else {
                    error("tile-fallback-invalid", path.description, "a fallback must be an opaque color token")
                    return nil
                }
                colors[mode] = Self.hex(color)
            }
            fallbackColors = colors
        }
        return TileUse(role: role, binding: name, paint: paint, pattern: pattern, fills: fills,
                       fallbackColors: fallbackColors, geometryMatches: paint.catalogDigest == digest,
                       catalogFile: catalogFile)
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
            palettes: palettes.values.sorted { $0.id < $1.id },
            styles: styles.sorted { order.firstIndex(of: $0.role)! < order.firstIndex(of: $1.role)! })
    }
}
