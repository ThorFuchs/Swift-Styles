import Foundation

/// A color as a 24-bit RGB value.
public struct ThemeColorValue: Equatable, Hashable, Sendable {
    public let rgb: UInt32

    public init(rgb: UInt32) { self.rgb = rgb & 0xFF_FFFF }

    /// A `#RRGGBB` color.
    public init?(hex: String) {
        guard let rgb = ThemeHex.rgb(hex) else { return nil }
        self.rgb = rgb
    }

    /// `#RRGGBB`.
    public var hex: String { ThemeHex.hex(rgb) }
}

/// A length in CSS pixels or rem.
public struct ThemeLength: Equatable, Sendable {
    public let value: Double
    public let unit: ThemeScaleUnit

    public init(_ value: Double, _ unit: ThemeScaleUnit = .px) {
        self.value = value == 0 ? 0 : value
        self.unit = unit == .ratio ? .px : unit
    }

    /// The length in points, taking a rem as 16 px and a px as 0.75 pt.
    public var points: Double { (unit == .rem ? value * 16 : value) * 0.75 }
}

/// A font family with the generic family that stands in for it.
public struct ResolvedFont: Equatable, Sendable {
    /// The family name that stands for the platform's own interface font
    /// (San Francisco on Apple platforms), as in CSS.
    public static let systemFamily = "system-ui"

    public let family: String
    public let generic: GenericFontFamily

    /// Whether the family is the platform's interface font.
    public var isSystem: Bool { family == Self.systemFamily }

    public init(family: String, generic: GenericFontFamily) {
        self.family = family
        self.generic = generic
    }
}

/// A background: a color, or a gradient of two colors.
public enum ResolvedSurface: Equatable, Sendable {
    case solid(ThemeColorValue)
    /// 0 degrees runs from left to right.
    case linear(ThemeColorValue, ThemeColorValue, degrees: Double)
}

/// The layout of a role, in lengths.
public struct ResolvedRoleLayout: Equatable, Sendable {
    /// Line height as a multiple of the font size.
    public var leading: Double?
    public var alignment: StyleAlignment?
    public var firstLineIndent: ThemeLength?
    public var before: ThemeLength?
    public var after: ThemeLength?
    public var indent: ThemeLength?
    public var itemSpacing: ThemeLength?
    public var markerPosition: StyleMarkerPosition?
    /// The widest the role may be, such as an image or a diagram.
    public var measure: ThemeLength?

    public init(
        leading: Double? = nil, alignment: StyleAlignment? = nil, firstLineIndent: ThemeLength? = nil,
        before: ThemeLength? = nil, after: ThemeLength? = nil, indent: ThemeLength? = nil,
        itemSpacing: ThemeLength? = nil, markerPosition: StyleMarkerPosition? = nil, measure: ThemeLength? = nil
    ) {
        self.measure = measure
        self.leading = leading
        self.alignment = alignment
        self.firstLineIndent = firstLineIndent
        self.before = before
        self.after = after
        self.indent = indent
        self.itemSpacing = itemSpacing
        self.markerPosition = markerPosition
    }
}

/// A border of one side, in lengths and colors.
public enum ResolvedBorder: Equatable, Sendable {
    /// No line, even where the target draws one by default.
    case zero
    case line(width: ThemeLength, color: ThemeColorValue, style: StyleBorderStyle)
}

/// The box of a role. `nil` means the theme doesn't say, so the target's default applies.
public struct ResolvedRoleBox: Equatable, Sendable {
    public var paddingBlock: ThemeLength?
    public var paddingInline: ThemeLength?
    public var borderTop: ResolvedBorder?
    public var borderEnd: ResolvedBorder?
    public var borderBottom: ResolvedBorder?
    public var borderStart: ResolvedBorder?
    public var radius: ThemeLength?

    public init(
        paddingBlock: ThemeLength? = nil, paddingInline: ThemeLength? = nil, borderTop: ResolvedBorder? = nil,
        borderEnd: ResolvedBorder? = nil, borderBottom: ResolvedBorder? = nil, borderStart: ResolvedBorder? = nil,
        radius: ThemeLength? = nil
    ) {
        self.paddingBlock = paddingBlock
        self.paddingInline = paddingInline
        self.borderTop = borderTop
        self.borderEnd = borderEnd
        self.borderBottom = borderBottom
        self.borderStart = borderStart
        self.radius = radius
    }

    /// Whether the theme sets nothing of the box.
    public var isEmpty: Bool { self == ResolvedRoleBox() }

    /// The one line of a diagram part, whose sides are all alike.
    public var line: ResolvedBorder? { borderTop }

    /// Whether any side has a line.
    var hasLine: Bool {
        [borderTop, borderEnd, borderBottom, borderStart].contains { if case .line? = $0 { true } else { false } }
    }
}

/// The style of a role with every reference resolved. `nil` means the role
/// inherits the value from where it appears.
public struct ResolvedRoleStyle: Equatable, Sendable, Identifiable {
    public let role: DocumentStyleRole
    public var id: DocumentStyleRole { role }
    public var font: ResolvedFont?
    public var foreground: ThemeColorValue?
    public var size: ThemeLength?
    public var surface: ResolvedSurface?
    public var text: SemanticTextOverrides
    public var layout: ResolvedRoleLayout
    public var marker: StyleMarkerKind?
    /// The colors of data series, for roles that have them (diagrams).
    public var palette: [ThemeColorValue]?
    public var box: ResolvedRoleBox

    public init(
        role: DocumentStyleRole, font: ResolvedFont? = nil, foreground: ThemeColorValue? = nil,
        size: ThemeLength? = nil, surface: ResolvedSurface? = nil, text: SemanticTextOverrides = .init(),
        layout: ResolvedRoleLayout = .init(), marker: StyleMarkerKind? = nil, palette: [ThemeColorValue]? = nil,
        box: ResolvedRoleBox = .init()
    ) {
        self.box = box
        self.palette = palette
        self.role = role
        self.font = font
        self.foreground = foreground
        self.size = size
        self.surface = surface
        self.text = text
        self.layout = layout
        self.marker = marker
    }
}

/// Something a projector can't show as the theme says.
public enum ThemeIssue: String, Sendable, Equatable {
    /// A font family isn't available, so a fallback is used.
    case fontFallback
    /// Text and background have a contrast below 4.5:1.
    case lowContrast
    /// Strong, emphasis or a link look like plain text.
    case emphasisNotDistinct
}

/// A note about a role in a mode.
public struct ThemeDiagnostic: Equatable, Sendable {
    public let issue: ThemeIssue
    public let role: DocumentStyleRole
    public let mode: ThemeMode
    public let detail: String

    public init(_ issue: ThemeIssue, role: DocumentStyleRole, mode: ThemeMode, detail: String) {
        self.issue = issue
        self.role = role
        self.mode = mode
        self.detail = detail
    }
}

/// A theme in one mode, with every role resolved.
public struct ResolvedThemeMode: Equatable, Sendable {
    public let mode: ThemeMode
    public let paper: ThemeColorValue
    public let ink: ThemeColorValue
    public let accent: ThemeColorValue
    public let muted: ThemeColorValue
    public let rule: ThemeColorValue
    public let code: ThemeColorValue
    /// Line height of the body as a multiple of its font size.
    public let leading: Double
    /// The widest a line of body text should be.
    public let measure: ThemeLength
    /// The space between paragraphs.
    public let paragraphSpacing: ThemeLength
    /// The colors of data series in charts and diagrams, in order: the
    /// diagram role's palette, `palette/categorical`, or the accent
    /// followed by a fixed color-blind-safe set.
    public let palette: [ThemeColorValue]
    /// One style for each role, in the order of `DocumentStyleRole.allCases`.
    public let styles: [ResolvedRoleStyle]

    /// The style of a role.
    public func style(for role: DocumentStyleRole) -> ResolvedRoleStyle {
        styles.first { $0.role == role } ?? ResolvedRoleStyle(role: role)
    }
}

/// A theme ready for a projector, in both modes.
public struct ResolvedTheme: Equatable, Sendable {
    public let id: UUID
    public let revision: Int
    public let name: String
    /// A digest of everything that decides how the theme looks: the
    /// validated theme with a document's changes. Equal identities resolve
    /// to equal values, so renderers key their caches by it.
    public let styleIdentity: String
    /// The document's changes that were applied.
    public let overrides: DocumentStyleOverrides
    public let light: ResolvedThemeMode
    public let dark: ResolvedThemeMode
    public let diagnostics: [ThemeDiagnostic]
    /// The properties the theme and the document's changes set for each role.
    /// Everything else in `light` and `dark` is a default.
    public let assignedProperties: [DocumentStyleRole: Set<DocumentStyleProperty>]

    public func mode(_ mode: ThemeMode) -> ResolvedThemeMode { mode == .light ? light : dark }

    /// Resolves a theme, filling in the defaults a role doesn't set: body
    /// 17 px, headings bold, links underlined in the accent color, code in a
    /// monospaced font, and so on.
    public init(_ theme: StyleTheme, overrides: DocumentStyleOverrides = .init()) throws {
        let theme = try (overrides.changesNothing ? theme.validated() : theme.applying(overrides))
        var diagnostics: [ThemeDiagnostic] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Themes that use nothing of format 5 keep the identity they had before format 5.
        let format = max(StyleTheme.baselineFormatVersion, theme.requiredFormatVersion)
        var identity = Data("document-styles/\(format)\n".utf8)
        identity.append(try encoder.encode(theme))
        styleIdentity = SHA256Digest.hex(of: identity)
        self.overrides = overrides
        id = theme.id
        revision = theme.revision
        name = theme.name
        assignedProperties = Dictionary(
            theme.styles.map { ($0.role, $0.explicitProperties) }, uniquingKeysWith: { first, _ in first })
        light = try Self.resolve(theme, mode: .light, diagnostics: &diagnostics)
        dark = try Self.resolve(theme, mode: .dark, diagnostics: &diagnostics)
        self.diagnostics = diagnostics
    }

    private static func resolve(
        _ theme: StyleTheme, mode: ThemeMode, diagnostics: inout [ThemeDiagnostic]
    ) throws -> ResolvedThemeMode {
        let scales = Dictionary(theme.scales.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let surfaces = Dictionary(theme.surfaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func color(_ ref: String) throws -> ThemeColorValue {
            guard let hex = theme.color(ref, mode: mode), let value = ThemeColorValue(hex: hex) else {
                throw StyleThemeError.missingReference(ref)
            }
            return value
        }
        func optionalColor(_ ref: String, fallback: ThemeColorValue) throws -> ThemeColorValue {
            theme.colors.contains { $0.id == ref } ? try color(ref) : fallback
        }
        func length(_ ref: String, kind: ThemeScaleKind) throws -> ThemeLength {
            guard let scale = scales[ref], scale.kind == kind else { throw StyleThemeError.missingReference(ref) }
            return ThemeLength(scale.value, scale.unit)
        }
        func spacing(_ binding: StyleSpacingBinding?) throws -> ThemeLength? {
            switch binding {
            case nil: nil
            case .zero?: ThemeLength(0)
            case .token(let ref)?: try length(ref, kind: .spacing)
            }
        }
        func border(_ binding: StyleBorderBinding?) throws -> ResolvedBorder? {
            switch binding {
            case nil: nil
            case .zero?: .zero
            case .line(let width, let ref, let style)?:
                .line(width: try length(width, kind: .spacing), color: try color(ref), style: style)
            }
        }
        func leading(_ ref: String) throws -> Double {
            guard let scale = scales[ref], scale.kind == .leading else { throw StyleThemeError.missingReference(ref) }
            return scale.value
        }
        func conventional(_ id: String) -> String? { scales[id] == nil ? nil : id }

        let paper = try color("color/paper")
        let ink = try color("color/ink")
        let accent = try optionalColor("color/accent", fallback: ink)
        let muted = try optionalColor("color/muted", fallback: ink)
        let rule = try optionalColor("color/rule", fallback: muted)
        let code = try optionalColor("color/code", fallback: paper)
        let body = theme.style(for: .body)
        let measure =
            try (body?.layout?.measureRef ?? conventional("scale/measure")).map { try length($0, kind: .measure) }
            ?? ThemeLength(720)
        let paragraphSpacing =
            try conventional("scale/spacing-3").map { try length($0, kind: .spacing) } ?? ThemeLength(16)
        let bodyLeading =
            try (body?.layout?.leadingRef ?? conventional("scale/leading")).map(leading) ?? 1.5
        let bodyInk = try body?.foregroundRef.map(color) ?? ink

        func palette(_ ref: String) throws -> [ThemeColorValue] {
            guard let palette = theme.palette(ref) else { throw StyleThemeError.missingReference(ref) }
            return try (mode == .light ? palette.light : palette.dark).map { hex in
                guard let value = ThemeColorValue(hex: hex) else { throw StyleThemeError.invalidColor(hex) }
                return value
            }
        }
        let categorical: [ThemeColorValue] =
            if let ref = theme.style(for: .diagram)?.paletteRef ?? theme.palette("palette/categorical")?.id {
                try palette(ref)
            } else {
                [accent] + Self.fallbackPalette.compactMap(ThemeColorValue.init(hex:)).filter { $0 != accent }
            }
        let codeFont =
            theme.style(for: .code)?.fontRef.flatMap(theme.font).map {
                ResolvedFont(family: $0.family, generic: $0.generic)
            } ?? ResolvedFont(family: "Menlo", generic: .monospace)

        // Default sizes follow the body size and its unit (17 px when the
        // theme gives none): 34/25/21 px headings, 14 px captions with 17 px.
        let bodySize =
            try theme.style(for: .body)?.sizeRef.map { try length($0, kind: .typeSize) } ?? ThemeLength(17)
        func relative(_ px: Double) -> ThemeLength {
            let scaled = bodySize.value * px / 17
            return ThemeLength(
                bodySize.unit == .rem ? (scaled * 1000).rounded() / 1000 : (scaled * 2).rounded() / 2, bodySize.unit)
        }

        var styles: [ResolvedRoleStyle] = []
        for role in DocumentStyleRole.allCases {
            let source = theme.style(for: role) ?? ThemeRoleStyle(role: role)
            let allowed = role.properties
            var style = ResolvedRoleStyle(role: role)

            if allowed.contains(.font), let ref = source.fontRef, let font = theme.font(ref) {
                style.font = ResolvedFont(family: font.family, generic: font.generic)
            } else if role == .code || role == .inlineCode {
                style.font = codeFont
            }

            if allowed.contains(.foreground), let ref = source.foregroundRef {
                style.foreground = try color(ref)
            } else if role == .link {
                style.foreground = accent
            } else if role == .paper {
                style.foreground = paper
            } else if role == .thematicBreak || role == .table {
                style.foreground = rule
            } else if [.figureCaption, .rendererDiagnostic, .unsupportedContent, .pageHeader, .pageFooter].contains(role) {
                style.foreground = muted
            } else if role == .pageWatermark {
                style.foreground = accent
            } else if role.isTaskMarker {
                style.foreground = bodyInk
            } else if let kind = role.alertKind, let colors = Self.alertColors[kind] {
                style.foreground = ThemeColorValue(hex: mode == .light ? colors.0 : colors.1)
            }

            if allowed.contains(.size), let ref = source.sizeRef {
                style.size = try length(ref, kind: .typeSize)
            } else {
                switch role {
                case .body: style.size = ThemeLength(17)
                case .h6: style.size = bodySize
                case .h1: style.size = relative(34)
                case .h2: style.size = relative(25)
                case .h3, .h4, .h5: style.size = relative(21)
                case .figureCaption, .footnote, .pageHeader, .pageFooter: style.size = relative(14)
                case .checkedMarker, .uncheckedMarker: style.size = relative(16)
                default: break
                }
            }

            var text = source.text ?? .init()
            if !allowed.contains(.weight) { text.weight = nil }
            if !allowed.contains(.slant) { text.slant = nil }
            if !allowed.contains(.decoration) { text.decoration = nil }
            if role == .strong && text.weight == nil { text.weight = .bolder }
            if role == .emphasis && text.slant == nil { text.slant = .italic }
            if role.isHeading && text.weight == nil { text.weight = .bold }
            if role == .link && text.decoration == nil { text.decoration = .underline }
            if role == .strikethrough && text.decoration == nil { text.decoration = .lineThrough }
            style.text = text
            let plainStrong =
                role == .strong && text.weight == .normal && text.slant != .italic && text.decoration != .underline
            let plainEmphasis =
                role == .emphasis && text.slant == .normal && (text.weight ?? .normal) == .normal
                && text.decoration != .underline
            let plainLink = role == .link && text.decoration == StyleTextDecoration.none
            if plainStrong || plainEmphasis || plainLink {
                diagnostics.append(
                    .init(
                        .emphasisNotDistinct, role: role, mode: mode,
                        detail: "\(role.title) may look like plain text."))
            }

            let bindings = source.layout ?? .init()
            // Figures, rules and tables stand apart like paragraphs.
            let spaced = role.isFigure || role == .thematicBreak || role == .table || role.isAlert
            style.layout = ResolvedRoleLayout(
                leading: role == .body ? bodyLeading : try bindings.leadingRef.map(leading),
                alignment: bindings.alignment
                    ?? (role.isFigure || role == .figureCaption ? .center : nil),
                firstLineIndent: try spacing(bindings.firstLineIndent),
                before: try spacing(bindings.before)
                    ?? (role == .table ? ThemeLength(0) : spaced ? paragraphSpacing : nil),
                after: try spacing(bindings.after) ?? (role == .paragraph || spaced ? paragraphSpacing : nil),
                indent: try spacing(bindings.indent) ?? (role.isList ? ThemeLength(24) : nil),
                itemSpacing: try spacing(bindings.itemSpacing) ?? (role == .listItem ? ThemeLength(4) : nil),
                markerPosition: bindings.markerPosition ?? (role.isList ? .outside : nil),
                measure: role == .body ? nil : try bindings.measureRef.map { try length($0, kind: .measure) })
            let box = source.box ?? .init()
            style.box = ResolvedRoleBox(
                paddingBlock: try spacing(box.paddingBlock), paddingInline: try spacing(box.paddingInline),
                borderTop: try border(box.borderTop), borderEnd: try border(box.borderEnd),
                borderBottom: try border(box.borderBottom), borderStart: try border(box.borderStart),
                radius: try spacing(box.radius))
            if role == .diagram { style.palette = categorical }

            if role == .inlineCode && style.size == nil {
                // Slightly smaller than the text around it, as monospaced
                // faces look larger: 15 px with a 17 px body.
                style.size = relative(17 * 0.88)
            }
            if allowed.contains(.surface), let ref = source.surfaceRef, let surface = surfaces[ref] {
                let first = mode == .light ? surface.light : surface.dark
                let second = mode == .light ? surface.lightSecondary : surface.darkSecondary
                guard let a = ThemeColorValue(hex: first), let b = ThemeColorValue(hex: second) else {
                    throw StyleThemeError.invalidResource(ref)
                }
                style.surface = a == b ? .solid(a) : .linear(a, b, degrees: 0)
            } else if role == .inlineCode {
                style.surface = .solid(code)
            } else if role.isTaskMarker {
                style.surface = .solid(paper)
            }

            if role.requiresFormat8 {
                // The title block and the contents follow the headings and the text.
                func resolved(_ role: DocumentStyleRole) -> ResolvedRoleStyle {
                    styles.first { $0.role == role } ?? ResolvedRoleStyle(role: role)
                }
                let model: ResolvedRoleStyle? =
                    switch role {
                    case .documentTitle: resolved(.h1)
                    case .contentsTitle: resolved(.h2)
                    case .contentsChapter: resolved(.contentsEntry)
                    default: nil
                    }
                if let model {
                    style.font = style.font ?? model.font
                    style.foreground = style.foreground ?? model.foreground
                    style.text.slant = style.text.slant ?? model.text.slant
                    if role == .contentsChapter {
                        style.text.weight = style.text.weight ?? .bold
                        style.layout.leading = style.layout.leading ?? model.layout.leading
                        style.size = style.size ?? model.size
                    } else {
                        style.text.weight = style.text.weight ?? model.text.weight
                        style.layout.alignment = style.layout.alignment ?? model.layout.alignment
                        style.size =
                            style.size
                            ?? model.size.map { role == .documentTitle ? ThemeLength($0.value * 1.4, $0.unit) : $0 }
                    }
                } else if role == .documentSubtitle {
                    style.size = style.size ?? ThemeLength(bodySize.value * 1.25, bodySize.unit)
                } else if role == .documentByline {
                    style.foreground = style.foreground ?? muted
                }
                let gap = resolved(.paragraph).layout.after ?? paragraphSpacing
                switch role {
                case .contentsEntry:
                    style.layout.indent = style.layout.indent ?? ThemeLength(16)
                    style.layout.after = style.layout.after ?? ThemeLength(4)
                case .contentsChapter:
                    style.layout.before = style.layout.before ?? ThemeLength(8)
                    style.layout.after = style.layout.after ?? ThemeLength(4)
                default:
                    style.layout.after = style.layout.after ?? (role.isContents || role == .documentTitle ? ThemeLength(16) : gap)
                    if role != .documentByline { style.layout.leading = style.layout.leading ?? 1.2 }
                }
            }

            // Check the contrast where the background is known: the role's
            // own surface, or the paper.
            let checked = style.foreground ?? (style.surface != nil ? bodyInk : nil)
            // Page furniture is checked by the page projector, which knows the
            // background of each kind of page.
            if role != .paper, !role.isPageFurniture, let foreground = checked {
                let backgrounds: [ThemeColorValue] =
                    // The words of a code block stand on its background.
                    switch role.isCodeToken ? styles.first(where: { $0.role == .code })?.surface : style.surface {
                    case .solid(let fill)?: [fill]
                    case .linear(let a, let b, _)?: [a, b]
                    case nil: [paper]
                    }
                // An alert's foreground colors its title; its text keeps the
                // body color and must be readable on the surface too.
                let texts = role.isAlert && style.surface != nil ? [foreground, bodyInk] : [foreground]
                if backgrounds.contains(where: { fill in
                    texts.contains { (ThemeHex.contrast($0.hex, fill.hex) ?? 0) < 4.5 }
                }) {
                    diagnostics.append(
                        .init(
                            .lowContrast, role: role, mode: mode,
                            detail: "\(role.title) has a contrast below 4.5:1 in \(mode.rawValue)."))
                }
            }
            style.marker =
                source.marker ?? (role == .unorderedMarker ? .disc : role == .orderedMarker ? .decimal : nil)
            styles.append(style)
        }
        return ResolvedThemeMode(
            mode: mode, paper: paper, ink: ink, accent: accent, muted: muted, rule: rule, code: code,
            leading: bodyLeading, measure: measure, paragraphSpacing: paragraphSpacing, palette: categorical,
            styles: styles)
    }

    /// GitHub's alert colors, light and dark, for themes that set none.
    static let alertColors: [String: (String, String)] = [
        "note": ("#0969DA", "#4493F8"), "tip": ("#1A7F37", "#3FB950"), "important": ("#8250DF", "#AB7DF8"),
        "warning": ("#9A6700", "#D29922"), "caution": ("#D1242F", "#F85149"),
    ]

    /// Okabe and Ito's eight colors without black, which stay apart for
    /// most kinds of color blindness.
    static let fallbackPalette = ["#E69F00", "#56B4E9", "#009E73", "#F0E442", "#0072B2", "#D55E00", "#CC79A7"]
}
