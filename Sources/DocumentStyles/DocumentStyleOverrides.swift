// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// The style a single document asks for, such as in its front matter: a
/// theme by ID or name, and changes to that theme's resources and roles.
///
/// Changes may only name resources and roles of the theme model; there is no
/// way to pass CSS or Typst. A change to a resource the theme doesn't have,
/// or one that makes the theme invalid, is an error, so a document never
/// looks different without saying why.
///
/// ```yaml
/// reader:
///   theme: Petrol
///   page: Book 170 × 240
///   colors:
///     color/accent: { light: "#0B6E75", dark: "#5CC8CF" }
///   fonts:
///     font/body: Literata
///   scales:
///     scale/body: 18
///   styles:
///     heading.1: { foregroundRef: color/accent }
///     diagram: { paletteRef: palette/categorical }
/// ```
public struct DocumentStyleOverrides: Codable, Equatable, Sendable {
    /// A color for each mode.
    public struct ColorValue: Codable, Equatable, Sendable {
        public var light: String
        public var dark: String

        public init(light: String, dark: String) {
            self.light = light
            self.dark = dark
        }
    }

    /// The parts of a role's style to change; `nil` keeps the theme's.
    public struct RolePatch: Codable, Equatable, Sendable {
        public var fontRef: String?
        public var foregroundRef: String?
        public var sizeRef: String?
        public var surfaceRef: String?
        public var paletteRef: String?
        public var text: SemanticTextOverrides?
        public var layout: SemanticLayoutBindings?
        public var marker: StyleMarkerKind?
        public var box: SemanticBoxBindings?

        public init(
            fontRef: String? = nil, foregroundRef: String? = nil, sizeRef: String? = nil, surfaceRef: String? = nil,
            paletteRef: String? = nil, text: SemanticTextOverrides? = nil, layout: SemanticLayoutBindings? = nil,
            marker: StyleMarkerKind? = nil, box: SemanticBoxBindings? = nil
        ) {
            self.fontRef = fontRef
            self.foregroundRef = foregroundRef
            self.sizeRef = sizeRef
            self.surfaceRef = surfaceRef
            self.paletteRef = paletteRef
            self.text = text
            self.layout = layout
            self.marker = marker
            self.box = box
        }
    }

    /// The theme by ID or name; `nil` keeps the app's choice. Finding it is
    /// up to the app, which knows its library.
    public var theme: String?
    /// The page style by ID or name, for output with pages; `nil` keeps the
    /// app's choice. It is independent of the theme and changes nothing in it.
    public var page: String?
    /// New values of existing colors, by ID. An alias becomes a plain color.
    public var colors: [String: ColorValue]
    /// New families of existing fonts, by ID.
    public var fonts: [String: String]
    /// New values of existing scale steps, by ID, in the step's unit.
    public var scales: [String: Double]
    /// Changes to roles, by role ID such as `heading.1`.
    public var styles: [String: RolePatch]

    public init(
        theme: String? = nil, colors: [String: ColorValue] = [:], fonts: [String: String] = [:],
        scales: [String: Double] = [:], styles: [String: RolePatch] = [:], page: String? = nil
    ) {
        self.theme = theme
        self.page = page
        self.colors = colors
        self.fonts = fonts
        self.scales = scales
        self.styles = styles
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        theme = try container.decodeIfPresent(String.self, forKey: .theme)
        page = try container.decodeIfPresent(String.self, forKey: .page)
        colors = try container.decodeIfPresent([String: ColorValue].self, forKey: .colors) ?? [:]
        fonts = try container.decodeIfPresent([String: String].self, forKey: .fonts) ?? [:]
        scales = try container.decodeIfPresent([String: Double].self, forKey: .scales) ?? [:]
        styles = try container.decodeIfPresent([String: RolePatch].self, forKey: .styles) ?? [:]
    }

    /// Whether the overrides change nothing in a theme.
    public var changesNothing: Bool { colors.isEmpty && fonts.isEmpty && scales.isEmpty && styles.isEmpty }

    /// A stable text of the changes, for the style identity. The theme
    /// choice isn't part of it: the chosen theme's own identity is. Neither is
    /// the page style, which has its own identity.
    var canonicalData: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var changes = self
        changes.theme = nil
        changes.page = nil
        return (try? encoder.encode(changes)) ?? Data()
    }
}

extension StyleTheme {
    /// The theme with a document's changes, validated. The result keeps
    /// the theme's identity and revision; its format is raised only as far
    /// as the changes need.
    public func applying(_ overrides: DocumentStyleOverrides) throws -> StyleTheme {
        var result = self
        for (id, value) in overrides.colors.sorted(by: { $0.key < $1.key }) {
            guard let index = result.colors.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            result.colors[index].light = value.light
            result.colors[index].dark = value.dark
            result.colors[index].alias = nil
        }
        for (id, family) in overrides.fonts.sorted(by: { $0.key < $1.key }) {
            guard let index = result.fonts.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            result.fonts[index].family = family
        }
        for (id, value) in overrides.scales.sorted(by: { $0.key < $1.key }) {
            guard let index = result.scales.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            result.scales[index].value = value
        }
        for (id, patch) in overrides.styles.sorted(by: { $0.key < $1.key }) {
            guard let role = DocumentStyleRole(rawValue: id) else { throw StyleThemeError.invalidRole(id) }
            let index = result.styles.firstIndex { $0.role == role }
            var style = index.map { result.styles[$0] } ?? ThemeRoleStyle(role: role)
            if let value = patch.fontRef { style.fontRef = value }
            if let value = patch.foregroundRef { style.foregroundRef = value }
            if let value = patch.sizeRef { style.sizeRef = value }
            if let value = patch.surfaceRef { style.surfaceRef = value }
            if let value = patch.paletteRef { style.paletteRef = value }
            if let value = patch.marker { style.marker = value }
            if let value = patch.text {
                var text = style.text ?? .init()
                if let weight = value.weight { text.weight = weight }
                if let slant = value.slant { text.slant = slant }
                if let decoration = value.decoration { text.decoration = decoration }
                style.text = text
            }
            if let value = patch.layout {
                var layout = style.layout ?? .init()
                if let ref = value.leadingRef { layout.leadingRef = ref }
                if let ref = value.measureRef { layout.measureRef = ref }
                if let alignment = value.alignment { layout.alignment = alignment }
                if let binding = value.firstLineIndent { layout.firstLineIndent = binding }
                if let binding = value.before { layout.before = binding }
                if let binding = value.after { layout.after = binding }
                if let binding = value.indent { layout.indent = binding }
                if let binding = value.itemSpacing { layout.itemSpacing = binding }
                if let position = value.markerPosition { layout.markerPosition = position }
                style.layout = layout
            }
            if let value = patch.box {
                var box = style.box ?? .init()
                if let binding = value.paddingBlock { box.paddingBlock = binding }
                if let binding = value.paddingInline { box.paddingInline = binding }
                if let border = value.borderTop { box.borderTop = border }
                if let border = value.borderEnd { box.borderEnd = border }
                if let border = value.borderBottom { box.borderBottom = border }
                if let border = value.borderStart { box.borderStart = border }
                if let binding = value.radius { box.radius = binding }
                style.box = box
            }
            if let index {
                result.styles[index] = style
            } else {
                result.styles.append(style)
            }
        }
        result.formatVersion = max(result.formatVersion, result.requiredFormatVersion)
        return try result.validated()
    }
}
