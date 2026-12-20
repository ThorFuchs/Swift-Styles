// SPDX-License-Identifier: Apache-2.0
// The only module that connects DTCG token paths with document roles. It reads
// portable values (display family names, CSS px sizes) and writes them as a
// DocumentStyleOverrides patch of the theme's own resources. It imports neither
// Typography nor any font provider, so a family name is never looked up here.
import DesignTokensCore
import DocumentStyles

/// Which typography token styles which document role.
public struct DocumentStyleTokenMap: Hashable, Sendable {
    public var typography: [DocumentStyleRole: TokenPath]

    public init(typography: [DocumentStyleRole: TokenPath]) {
        self.typography = typography
    }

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
    /// The referenced type scale cannot represent the supplied CSS size.
    case invalidSizeScale(String)
    /// Two roles share a resource but their tokens disagree.
    case conflictingResource(String)
}

extension DocumentStyleTokenMap {
    /// A patch of `theme`'s font families and type sizes from the mapped typography tokens.
    /// Sizes are carried as the token's CSS px values in the theme's own scale unit.
    public func overrides(for theme: StyleTheme, tokens: PortableTheme) throws(DocumentStyleTokenError) -> DocumentStyleOverrides {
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
        return DocumentStyleOverrides(fonts: fonts, scales: scales)
    }

    /// `theme` with the mapped token values applied through DocumentStyles' own override rules.
    public func apply(_ tokens: PortableTheme, to theme: StyleTheme) throws -> StyleTheme {
        try theme.applying(overrides(for: theme, tokens: tokens))
    }

    /// `theme` resolved with the mapped token values as its overrides.
    public func resolve(_ tokens: PortableTheme, in theme: StyleTheme) throws -> ResolvedTheme {
        try ResolvedTheme(theme, overrides: overrides(for: theme, tokens: tokens))
    }
}
