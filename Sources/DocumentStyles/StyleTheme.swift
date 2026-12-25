// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// Why a theme isn't valid.
public enum StyleThemeError: Error, Equatable, Sendable, LocalizedError {
    case invalidIdentity
    case invalidResource(String)
    case duplicateResource(String)
    case missingReference(String)
    case cyclicReference(String)
    case invalidRole(String)
    case invalidColor(String)
    case unsavedTheme

    public var errorDescription: String? {
        switch self {
        case .invalidIdentity: "The theme’s name, version or number of resources is out of range."
        case .invalidResource(let id): "The resource “\(id)” isn’t valid."
        case .duplicateResource(let id): "The resource “\(id)” appears twice."
        case .missingReference(let id): "The theme refers to “\(id)”, which it doesn’t contain."
        case .cyclicReference(let path): "The colors refer to each other in a circle: \(path)."
        case .invalidRole(let role): "The style of “\(role)” isn’t valid."
        case .invalidColor(let text): "“\(text)” isn’t a color like #1A2B3C."
        case .unsavedTheme: "The theme hasn’t been saved yet."
        }
    }
}

/// Light or dark: the two color modes of a theme.
public enum ThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case light = "Light"
    case dark = "Dark"
    public var id: String { rawValue }
}

/// Where a theme comes from.
public enum ThemeOrigin: String, Codable, Sendable {
    /// Shipped with the app; never changed.
    case builtin
    /// Made by the user.
    case personal
}

/// The theme a theme was copied from, for provenance only.
public struct ThemeBasedOn: Codable, Equatable, Sendable {
    public var id: UUID
    public var revision: Int

    public init(id: UUID, revision: Int) {
        self.id = id
        self.revision = revision
    }
}

/// A generic font family that stands in when a family isn't available.
public enum GenericFontFamily: String, Codable, CaseIterable, Sendable {
    case serif
    case sansSerif = "sans-serif"
    case monospace
}

/// A font of a theme, by family name.
public struct ThemeFont: Codable, Equatable, Sendable, Identifiable {
    /// A stable ID such as `font/body`.
    public var id: String
    public var label: String
    /// The family name, such as `Literata`.
    public var family: String
    /// `serif`, `sans-serif` or `monospace`.
    public var fallback: String

    public init(id: String, label: String, family: String, fallback: GenericFontFamily) {
        self.id = id
        self.label = label
        self.family = family
        self.fallback = fallback.rawValue
    }

    /// The generic family, `serif` if the stored one is unknown.
    public var generic: GenericFontFamily { GenericFontFamily(rawValue: fallback) ?? .serif }
}

/// A color of a theme with a value for each mode, or an alias of another
/// color of the same theme.
public struct ThemeColor: Codable, Equatable, Sendable, Identifiable {
    /// A stable ID such as `color/accent`.
    public var id: String
    public var label: String
    /// `#RRGGBB`; empty for an alias.
    public var light: String
    /// `#RRGGBB`; empty for an alias.
    public var dark: String
    /// The ID of the color this one stands for.
    public var alias: String?

    public init(id: String, label: String, light: String, dark: String) {
        self.id = id
        self.label = label
        self.light = light
        self.dark = dark
        self.alias = nil
    }

    public init(id: String, label: String, alias: String) {
        self.id = id
        self.label = label
        self.light = ""
        self.dark = ""
        self.alias = alias
    }
}

/// A background of a theme: a color, or a gradient of two colors from left
/// to right, for each mode.
public struct ThemeSurface: Codable, Equatable, Sendable, Identifiable {
    /// A stable ID such as `surface/code`.
    public var id: String
    public var label: String
    public var light: String
    public var lightSecondary: String
    public var dark: String
    public var darkSecondary: String

    /// A gradient; the same color twice is a plain color.
    public init(id: String, label: String, light: String, lightSecondary: String, dark: String, darkSecondary: String) {
        self.id = id
        self.label = label
        self.light = light
        self.lightSecondary = lightSecondary
        self.dark = dark
        self.darkSecondary = darkSecondary
    }

    /// A plain color.
    public init(id: String, label: String, light: String, dark: String) {
        self.init(id: id, label: label, light: light, lightSecondary: light, dark: dark, darkSecondary: dark)
    }
}

/// An ordered list of colors for each mode, such as the colors of the data
/// series in a chart (format 4). The first color is used first.
public struct ThemePalette: Codable, Equatable, Sendable, Identifiable {
    /// A stable ID such as `palette/categorical`.
    public var id: String
    public var label: String
    /// `#RRGGBB` colors, 2 to 16.
    public var light: [String]
    /// `#RRGGBB` colors, as many as `light`.
    public var dark: [String]

    public init(id: String, label: String, light: [String], dark: [String]) {
        self.id = id
        self.label = label
        self.light = light
        self.dark = dark
    }
}

/// What a scale step measures.
public enum ThemeScaleKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case typeSize = "Type Size"
    case spacing = "Spacing"
    case leading = "Leading"
    case measure = "Measure"

    public var id: String { rawValue }

    /// The units a step of this kind can have.
    public var acceptedUnits: [ThemeScaleUnit] {
        self == .leading ? [.ratio] : [.px, .rem]
    }

    /// Whether `value` in `unit` is in range for this kind.
    public func accepts(_ value: Double, unit: ThemeScaleUnit) -> Bool {
        guard value.isFinite, acceptedUnits.contains(unit) else { return false }
        switch self {
        case .spacing: return value > 0 && value <= (unit == .px ? 512 : 32)
        case .typeSize: return value >= (unit == .px ? 6 : 0.375) && value <= (unit == .px ? 128 : 8)
        case .measure: return value > 0 && value <= (unit == .px ? 2000 : 125)
        case .leading: return (0.8...3).contains(value)
        }
    }
}

/// The unit of a scale step. A `px` is a CSS pixel, 0.75 pt; a `rem` is 16 px.
public enum ThemeScaleUnit: String, Codable, CaseIterable, Sendable {
    case px, rem, ratio
}

/// A size, spacing, line height or line length of a theme.
public struct ThemeScale: Codable, Equatable, Sendable, Identifiable {
    /// A stable ID such as `scale/body`.
    public var id: String
    public var label: String
    public var kind: ThemeScaleKind
    public var value: Double
    /// The unit; `nil` is `px`, or `ratio` for leading.
    public var sourceUnit: ThemeScaleUnit?

    public init(id: String, label: String, kind: ThemeScaleKind, value: Double, unit: ThemeScaleUnit? = nil) {
        self.id = id
        self.label = label
        self.kind = kind
        self.value = value
        self.sourceUnit = unit
    }

    /// The unit, with the default filled in.
    public var unit: ThemeScaleUnit { sourceUnit ?? (kind == .leading ? .ratio : .px) }
}

/// How a theme styles one role, by reference to its resources.
public struct ThemeRoleStyle: Codable, Equatable, Sendable, Identifiable {
    public var role: DocumentStyleRole
    public var fontRef: String?
    public var foregroundRef: String?
    public var sizeRef: String?
    public var surfaceRef: String?
    public var text: SemanticTextOverrides?
    public var layout: SemanticLayoutBindings?
    public var marker: StyleMarkerKind?
    /// The palette of the role's data series (format 4).
    public var paletteRef: String?
    /// Padding, borders and corners (format 5).
    public var box: SemanticBoxBindings?

    public var id: String { role.rawValue }

    public init(
        role: DocumentStyleRole, fontRef: String? = nil, foregroundRef: String? = nil, sizeRef: String? = nil,
        surfaceRef: String? = nil, text: SemanticTextOverrides? = nil, layout: SemanticLayoutBindings? = nil,
        marker: StyleMarkerKind? = nil, paletteRef: String? = nil, box: SemanticBoxBindings? = nil
    ) {
        self.box = box
        self.paletteRef = paletteRef
        self.role = role
        self.fontRef = fontRef
        self.foregroundRef = foregroundRef
        self.sizeRef = sizeRef
        self.surfaceRef = surfaceRef
        self.text = text
        self.layout = layout
        self.marker = marker
    }

    /// Whether the style needs format version 3.
    public var requiresFormat3: Bool { requiredFormatVersion >= 3 }

    /// The oldest format version that can hold the style.
    public var requiredFormatVersion: Int {
        if role.requiresFormat8 { return 8 }
        if role.requiresFormat7 { return 7 }
        if role.requiresFormat6 { return 6 }
        if role.requiresFormat5 || box != nil { return 5 }
        if role.requiresFormat4 || paletteRef != nil || text?.decoration == .lineThrough { return 4 }
        return role.requiresFormat3 || text != nil || layout != nil || marker != nil ? 3 : 1
    }

    /// The properties the style sets.
    public var explicitProperties: Set<DocumentStyleProperty> {
        var result = text?.properties ?? []
        result.formUnion(layout?.properties ?? [])
        result.formUnion(box?.properties ?? [])
        if fontRef != nil { result.insert(.font) }
        if foregroundRef != nil { result.insert(.foreground) }
        if sizeRef != nil { result.insert(.size) }
        if surfaceRef != nil { result.insert(.surface) }
        if marker != nil { result.insert(.markerKind) }
        if paletteRef != nil { result.insert(.palette) }
        return result
    }
}

/// A document theme: fonts, colors for light and dark, backgrounds and
/// scales, and the style of each role in terms of them.
///
/// The JSON form exchanges themes between applications. Decoding omits
/// unknown fields such as native surface effects. Preserve the original
/// data and check for losses before writing a converted theme.
public struct StyleTheme: Codable, Equatable, Sendable, Identifiable {
    /// The newest format version this package reads and writes.
    public static let currentFormatVersion = 8
    /// The version new and saved themes have unless they use something newer,
    /// so that apps with an older release keep reading them.
    static let baselineFormatVersion = 4

    public var formatVersion: Int
    public var id: UUID
    /// 0 until first saved, then counting up with each save.
    public var revision: Int
    public var origin: ThemeOrigin
    public var name: String
    public var summary: String
    public var category: String
    public var basedOn: ThemeBasedOn?
    public var fonts: [ThemeFont]
    public var colors: [ThemeColor]
    public var surfaces: [ThemeSurface]
    public var scales: [ThemeScale]
    /// Format 4; left out of the JSON when empty, so older themes read and
    /// write unchanged.
    public var palettes: [ThemePalette]
    public var styles: [ThemeRoleStyle]

    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, revision, origin, name, summary, category, basedOn, fonts, colors, surfaces, scales
        case palettes, styles
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        id = try container.decode(UUID.self, forKey: .id)
        revision = try container.decode(Int.self, forKey: .revision)
        origin = try container.decode(ThemeOrigin.self, forKey: .origin)
        name = try container.decode(String.self, forKey: .name)
        summary = try container.decode(String.self, forKey: .summary)
        category = try container.decode(String.self, forKey: .category)
        basedOn = try container.decodeIfPresent(ThemeBasedOn.self, forKey: .basedOn)
        fonts = try container.decode([ThemeFont].self, forKey: .fonts)
        colors = try container.decode([ThemeColor].self, forKey: .colors)
        surfaces = try container.decode([ThemeSurface].self, forKey: .surfaces)
        scales = try container.decode([ThemeScale].self, forKey: .scales)
        palettes = try container.decodeIfPresent([ThemePalette].self, forKey: .palettes) ?? []
        styles = try container.decode([ThemeRoleStyle].self, forKey: .styles)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(id, forKey: .id)
        try container.encode(revision, forKey: .revision)
        try container.encode(origin, forKey: .origin)
        try container.encode(name, forKey: .name)
        try container.encode(summary, forKey: .summary)
        try container.encode(category, forKey: .category)
        try container.encodeIfPresent(basedOn, forKey: .basedOn)
        try container.encode(fonts, forKey: .fonts)
        try container.encode(colors, forKey: .colors)
        try container.encode(surfaces, forKey: .surfaces)
        try container.encode(scales, forKey: .scales)
        if !palettes.isEmpty { try container.encode(palettes, forKey: .palettes) }
        try container.encode(styles, forKey: .styles)
    }

    public init(
        formatVersion: Int? = nil, id: UUID = UUID(), revision: Int = 0,
        origin: ThemeOrigin = .personal, name: String, summary: String = "", category: String = "",
        basedOn: ThemeBasedOn? = nil, fonts: [ThemeFont], colors: [ThemeColor], surfaces: [ThemeSurface],
        scales: [ThemeScale], palettes: [ThemePalette] = [], styles: [ThemeRoleStyle]
    ) {
        self.palettes = palettes
        self.formatVersion =
            formatVersion ?? max(Self.baselineFormatVersion, styles.map(\.requiredFormatVersion).max() ?? 1)
        self.id = id
        self.revision = revision
        self.origin = origin
        self.name = name
        self.summary = summary
        self.category = category
        self.basedOn = basedOn
        self.fonts = fonts
        self.colors = colors
        self.surfaces = surfaces
        self.scales = scales
        self.styles = styles
    }

    /// Whether the theme ships with the app.
    public var isBuiltin: Bool { origin == .builtin }

    /// The style of a role, if the theme sets one.
    public func style(for role: DocumentStyleRole) -> ThemeRoleStyle? {
        styles.first { $0.role == role }
    }

    /// The oldest format version that can hold the theme.
    public var requiredFormatVersion: Int {
        max(palettes.isEmpty ? 1 : 4, styles.map(\.requiredFormatVersion).max() ?? 1)
    }

    /// The palette with an ID.
    public func palette(_ id: String) -> ThemePalette? { palettes.first { $0.id == id } }

    /// The font with an ID.
    public func font(_ id: String) -> ThemeFont? { fonts.first { $0.id == id } }

    /// The value of a color in a mode, following aliases; `nil` if the color
    /// or an alias target is missing or the aliases form a circle.
    public func color(_ id: String, mode: ThemeMode) -> String? {
        var index: [String: ThemeColor] = [:]
        for token in colors { index[token.id] = token }
        var visited = Set<String>()
        var current = id
        while let token = index[current] {
            guard visited.insert(current).inserted else { return nil }
            if let alias = token.alias {
                current = alias
            } else {
                return mode == .light ? token.light : token.dark
            }
        }
        return nil
    }

    /// The font families the theme names, in order and without repeats.
    public var fontFamilies: [String] {
        var result: [String] = []
        for font in fonts where !result.contains(font.family) { result.append(font.family) }
        return result
    }

    /// A personal copy to edit, which remembers where it came from.
    public func customizedCopy(name: String? = nil) -> StyleTheme {
        var result = self
        result.id = UUID()
        result.name = name ?? "\(self.name) Copy"
        result.origin = .personal
        result.revision = 0
        result.formatVersion = max(formatVersion, requiredFormatVersion, 3)
        result.basedOn = ThemeBasedOn(id: id, revision: revision)
        return result
    }

    /// The theme with normalized colors, or why it isn't valid: every
    /// reference exists and has the right kind, colors don't refer to each
    /// other in a circle, and paper, body and ink are set.
    public func validated() throws -> StyleTheme {
        let name = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...Self.currentFormatVersion).contains(formatVersion), revision >= 0,
            (1...100).contains(name.count), summary.count <= 600, category.count <= 60,
            (1...12).contains(fonts.count), (2...32).contains(colors.count),
            (0...24).contains(surfaces.count), (1...48).contains(scales.count),
            (0...8).contains(palettes.count), (1...DocumentStyleRole.allCases.count).contains(styles.count),
            requiredFormatVersion <= formatVersion
        else { throw StyleThemeError.invalidIdentity }
        if let basedOn, basedOn.id == id { throw StyleThemeError.invalidIdentity }

        var seen = Set<String>()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-/.")
        func register(_ id: String, prefix: String) throws {
            guard id.hasPrefix(prefix), id.count <= 85, id.unicodeScalars.allSatisfy(allowed.contains) else {
                throw StyleThemeError.invalidResource(id)
            }
            guard seen.insert(id).inserted else { throw StyleThemeError.duplicateResource(id) }
        }
        for font in fonts {
            try register(font.id, prefix: "font/")
            guard !font.family.isEmpty, font.family.count <= 100, !font.label.isEmpty, font.label.count <= 60,
                GenericFontFamily(rawValue: font.fallback) != nil,
                !font.family.contains(where: { $0 == "\"" || $0 == "\\" || $0.isNewline })
            else { throw StyleThemeError.invalidResource(font.id) }
        }
        for color in colors {
            try register(color.id, prefix: "color/")
            guard !color.label.isEmpty else { throw StyleThemeError.invalidResource(color.id) }
            if color.alias == nil {
                _ = try ThemeHex.normalized(color.light)
                _ = try ThemeHex.normalized(color.dark)
            } else if !color.light.isEmpty || !color.dark.isEmpty {
                throw StyleThemeError.invalidResource(color.id)
            }
        }
        for surface in surfaces {
            try register(surface.id, prefix: "surface/")
            for value in [surface.light, surface.lightSecondary, surface.dark, surface.darkSecondary] {
                _ = try ThemeHex.normalized(value)
            }
        }
        for palette in palettes {
            try register(palette.id, prefix: "palette/")
            guard !palette.label.isEmpty, (2...16).contains(palette.light.count),
                palette.dark.count == palette.light.count
            else { throw StyleThemeError.invalidResource(palette.id) }
            for value in palette.light + palette.dark { _ = try ThemeHex.normalized(value) }
        }
        for scale in scales {
            try register(scale.id, prefix: "scale/")
            guard !scale.label.isEmpty, scale.kind.accepts(scale.value, unit: scale.unit) else {
                throw StyleThemeError.invalidResource(scale.id)
            }
        }

        // Aliases form one graph: every target exists and nothing loops.
        let colorIndex = Dictionary(colors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var finished = Set<String>()
        var path: [String] = []
        func visit(_ id: String) throws {
            if finished.contains(id) { return }
            guard let token = colorIndex[id] else { throw StyleThemeError.missingReference(id) }
            if path.contains(id) {
                throw StyleThemeError.cyclicReference((path + [id]).joined(separator: " → "))
            }
            path.append(id)
            if let next = token.alias { try visit(next) }
            path.removeLast()
            finished.insert(id)
        }
        for token in colors { try visit(token.id) }

        let fontIDs = Set(fonts.map(\.id))
        let surfaceIDs = Set(surfaces.map(\.id))
        let scaleIndex = Dictionary(scales.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var roles = Set<DocumentStyleRole>()
        for style in styles {
            let role = style.role
            guard roles.insert(role).inserted, style.requiredFormatVersion <= formatVersion else {
                throw StyleThemeError.invalidRole(role.id)
            }
            if formatVersion >= 3 {
                guard style.explicitProperties.isSubset(of: role.properties),
                    style.marker.map({ $0.isAllowed(for: role) }) ?? true
                else { throw StyleThemeError.invalidRole(role.id) }
            }
            func check(_ ref: String?, kind: ThemeScaleKind) throws {
                if let ref, scaleIndex[ref]?.kind != kind { throw StyleThemeError.missingReference(ref) }
            }
            if let layout = style.layout {
                try check(layout.leadingRef, kind: .leading)
                try check(layout.measureRef, kind: .measure)
                for binding in [layout.firstLineIndent, layout.before, layout.after, layout.indent, layout.itemSpacing]
                {
                    if case .token(let ref)? = binding { try check(ref, kind: .spacing) }
                }
            }
            if let box = style.box {
                // A part of a diagram has one line, so its sides can't differ.
                if role.isDiagramPart, !box.borders.isEmpty, box.borders.count != 4 || Set(box.borders).count != 1 {
                    throw StyleThemeError.invalidRole(role.id)
                }
                for binding in [box.paddingBlock, box.paddingInline, box.radius] {
                    if case .token(let ref)? = binding { try check(ref, kind: .spacing) }
                }
                for case .line(let width, let color, _) in box.borders {
                    try check(width, kind: .spacing)
                    guard colorIndex[color] != nil else { throw StyleThemeError.missingReference(color) }
                }
            }
            try check(style.sizeRef, kind: .typeSize)
            if let ref = style.fontRef, !fontIDs.contains(ref) { throw StyleThemeError.missingReference(ref) }
            if let ref = style.foregroundRef, colorIndex[ref] == nil {
                throw StyleThemeError.missingReference(ref)
            }
            if let ref = style.paletteRef, palette(ref) == nil { throw StyleThemeError.missingReference(ref) }
            if let ref = style.surfaceRef {
                guard role.permitsSurface else { throw StyleThemeError.invalidRole(role.id) }
                guard surfaceIDs.contains(ref) else { throw StyleThemeError.missingReference(ref) }
            }
        }
        guard colorIndex["color/paper"] != nil, colorIndex["color/ink"] != nil else {
            throw StyleThemeError.missingReference("color/paper, color/ink")
        }
        guard style(for: .paper)?.foregroundRef == "color/paper", style(for: .body)?.fontRef != nil,
            style(for: .body)?.foregroundRef != nil
        else { throw StyleThemeError.invalidRole("required paper and body styles") }

        var result = self
        result.name = name
        result.colors = try colors.map { token in
            var token = token
            if token.alias == nil {
                token.light = try ThemeHex.normalized(token.light)
                token.dark = try ThemeHex.normalized(token.dark)
            }
            return token
        }
        result.surfaces = try surfaces.map { surface in
            var surface = surface
            surface.light = try ThemeHex.normalized(surface.light)
            surface.lightSecondary = try ThemeHex.normalized(surface.lightSecondary)
            surface.dark = try ThemeHex.normalized(surface.dark)
            surface.darkSecondary = try ThemeHex.normalized(surface.darkSecondary)
            return surface
        }
        result.palettes = try palettes.map { palette in
            var palette = palette
            palette.light = try palette.light.map(ThemeHex.normalized)
            palette.dark = try palette.dark.map(ThemeHex.normalized)
            return palette
        }
        return result
    }

    /// The theme as JSON, the format the apps exchange.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// A theme read from JSON and validated.
    public static func decode(_ data: Data) throws -> StyleTheme {
        try JSONDecoder().decode(StyleTheme.self, from: data).validated()
    }
}

/// Colors as `#RRGGBB`.
public enum ThemeHex {
    /// The color in upper case, or why it isn't a `#RRGGBB` color.
    public static func normalized(_ text: String) throws -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rgb = rgb(value) else { throw StyleThemeError.invalidColor(value) }
        return hex(rgb)
    }

    /// The 24-bit value of a `#RRGGBB` color.
    public static func rgb(_ text: String) -> UInt32? {
        guard text.utf8.count == 7, text.first == "#",
            text.utf8.dropFirst().allSatisfy({
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            })
        else { return nil }
        return UInt32(text.dropFirst(), radix: 16)
    }

    /// `#RRGGBB` of a 24-bit value.
    public static func hex(_ rgb: UInt32) -> String {
        let digits = String(rgb & 0xFF_FFFF, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: 6 - digits.count) + digits
    }

    /// The WCAG contrast ratio of two colors, from 1 to 21.
    public static func contrast(_ foreground: String, _ background: String) -> Double? {
        guard let a = rgb(foreground), let b = rgb(background) else { return nil }
        func luminance(_ value: UInt32) -> Double {
            let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF].map { Double($0) / 255 }
            let linear = channels.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
        }
        let x = luminance(a)
        let y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
