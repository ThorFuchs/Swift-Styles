// SPDX-License-Identifier: Apache-2.0
// The only module that connects DTCG token paths with document roles. It reads
// portable values (display family names, CSS px sizes) and writes them as a
// DocumentStyleOverrides patch of the theme's own resources. It imports neither
// Typography nor any font provider, so a family name is never looked up here.
import ColorKit
import DesignTokensCore
import Foundation
import DocumentStyles

/// Which typography token styles which document role, and which colour token sets which theme colour.
public struct DocumentStyleTokenMap: Hashable, Sendable {
    public var typography: [DocumentStyleRole: TokenPath]
    /// Theme colour ID (such as `color/ink`) → colour token. The same path is read in the light and
    /// the dark token set.
    public var colors: [String: TokenPath]

    public init(typography: [DocumentStyleRole: TokenPath], colors: [String: TokenPath] = [:]) {
        self.typography = typography
        self.colors = colors
    }

    /// The crosswalk from the Graphics-Design foundation (`DTCGResolver.foundation`) to the theme IDs
    /// of `StyleTheme`. Body uses its composite, the first two heading levels use display and title.
    /// `typography.code` is left out: built-in themes size code from the body step, and 14 px code
    /// against 16 px body would be a conflict, not a choice. The five semantic colours that have a theme colour are mapped; `secondary`,
    /// `positive`, `negative`, `warning` and `missing` have none in `StyleTheme` and stay token-only.
    public static let foundation = DocumentStyleTokenMap(
        typography: [.body: "typography.body", .h1: "typography.display", .h2: "typography.title"],
        colors: ["color/paper": "color.semantic.paper", "color/ink": "color.semantic.ink", "color/muted": "color.semantic.muted",
                 "color/rule": "color.semantic.rule", "color/accent": "color.semantic.accent"])

    /// The foundation tokens a `StyleTheme` cannot carry: radius, stroke and marker dimensions, the
    /// zero spacing step, typography composites without a mapped role, and semantic colours without a
    /// theme colour. A legacy export lists them as lost instead of dropping them silently.
    public func notCarried(_ tokens: PortableTheme) -> [TokenPath] {
        let mapped = Set(typography.values).union(colors.values)
        return tokens.values.keys.filter { path in
            let text = path.description
            if mapped.contains(path) { return false }
            if ["dimension.radius.", "dimension.stroke.", "dimension.marker."].contains(where: text.hasPrefix) { return true }
            if text == "dimension.space.none" { return true }
            return text.hasPrefix("typography.") || text.hasPrefix("color.semantic.")
        }.sorted { $0.description < $1.description }
    }

    /// Foundation semantic colours that have no `StyleTheme` colour yet.
    public static let foundationTokenOnlyColors: [TokenPath] = [
        "color.semantic.secondary", "color.semantic.positive", "color.semantic.negative",
        "color.semantic.warning", "color.semantic.missing"]

    /// Body and code roles on the CT-D01 typography candidate tokens.
    public static let typographyCandidate = DocumentStyleTokenMap(typography: [
        .body: "font.body",
        .code: "font.code",
    ])
}

public enum DocumentStyleTokenError: Error, Equatable, Sendable {
    /// The theme has no style for the role, so there is no resource to patch.
    case roleWithoutStyle(DocumentStyleRole)
    /// The role's style names no font or size resource.
    case roleWithoutFontOrSize(DocumentStyleRole)
    case missingTypography(TokenPath)
    case missingColor(TokenPath)
    /// The theme has no colour with this ID, so there is nothing to patch.
    case colorNotInTheme(String)
    /// The referenced type scale cannot represent the supplied CSS size.
    case invalidSizeScale(String)
    /// Two roles share a resource but their tokens disagree.
    case conflictingResource(String)
}

extension DocumentStyleTokenMap {
    /// A patch of `theme`'s font families and type sizes from the mapped typography tokens.
    /// Sizes are carried as the token's CSS px values in the theme's own scale unit.
    /// Colours are read from `tokens` for light and from `dark` (or `tokens` again) for dark.
    public func overrides(for theme: StyleTheme, tokens: PortableTheme, dark: PortableTheme? = nil)
        throws(DocumentStyleTokenError) -> DocumentStyleOverrides {
        var colors: [String: DocumentStyleOverrides.ColorValue] = [:]
        for id in self.colors.keys.sorted() {
            let path = self.colors[id]!
            guard theme.colors.contains(where: { $0.id == id }) else { throw .colorNotInTheme(id) }
            guard let light = tokens.color(path), let darkColor = (dark ?? tokens).color(path) else { throw .missingColor(path) }
            colors[id] = .init(light: Self.hex(light), dark: Self.hex(darkColor))
        }
        var fonts: [String: String] = [:]
        var scales: [String: Double] = [:]
        for role in typography.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            let path = typography[role]!
            guard let style = tokens.typography(path) else { throw .missingTypography(path) }
            guard let roleStyle = theme.styles.first(where: { $0.role == role }) else { throw .roleWithoutStyle(role) }
            guard roleStyle.fontRef != nil || roleStyle.sizeRef != nil else { throw .roleWithoutFontOrSize(role) }
            if let fontRef = roleStyle.fontRef {
                if let existing = fonts[fontRef], existing != style.fontFamily { throw .conflictingResource(fontRef) }
                fonts[fontRef] = style.fontFamily
            }
            if let sizeRef = roleStyle.sizeRef {
                // Integration change: overrides use the destination scale's unit.
                guard let step = theme.scales.first(where: { $0.id == sizeRef }), step.kind == .typeSize else {
                    throw .invalidSizeScale(sizeRef)
                }
                let value: Double
                switch step.unit {
                case .px: value = style.fontSize
                case .rem: value = style.fontSize / 16
                case .ratio: throw .invalidSizeScale(sizeRef)
                }
                guard step.kind.accepts(value, unit: step.unit) else { throw .invalidSizeScale(sizeRef) }
                if let existing = scales[sizeRef], existing != value { throw .conflictingResource(sizeRef) }
                scales[sizeRef] = value
            }
        }
        return DocumentStyleOverrides(colors: colors, fonts: fonts, scales: scales)
    }

    static func hex(_ color: RGBColor) -> String {
        let channels = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()).clamped }
        return "#" + channels.map { String(format: "%02X", $0) }.joined()
            + (color.alpha < 1 ? String(format: "%02X", Int((color.alpha * 255).rounded()).clamped) : "")
    }

    /// `theme` with the mapped token values applied through DocumentStyles' own override rules.
    public func apply(_ tokens: PortableTheme, dark: PortableTheme? = nil, to theme: StyleTheme) throws -> StyleTheme {
        try theme.applying(overrides(for: theme, tokens: tokens, dark: dark))
    }

    /// `theme` resolved with the mapped token values as its overrides.
    public func resolve(_ tokens: PortableTheme, dark: PortableTheme? = nil, in theme: StyleTheme) throws -> ResolvedTheme {
        try ResolvedTheme(theme, overrides: overrides(for: theme, tokens: tokens, dark: dark))
    }
}

private extension Int {
    var clamped: Int { Swift.min(255, Swift.max(0, self)) }
}
