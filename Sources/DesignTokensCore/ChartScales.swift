// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

/// A versioned choice of chart colours: categorical order, sequential and diverging ramps, missing values and lines.
///
/// It extends a ``DiagramProfile`` and is always chosen by name. ``DiagramProfile/v1`` alone has no scale colours, and
/// nothing derives them from a similar token or palette name. A published version keeps its values; other values are a
/// new case. Store ``rawValue`` to record the choice. An unknown name fails to decode.
///
/// ```swift
/// let scales = try ChartScaleProfile.v1.binding().scales(for: .v1, context: ["theme": "midnight"])
/// let domain = try ChartDomain.sequential(from: 0, to: 40)      // from the analysis, never from the style
/// try scales.color(12, on: domain)                              // a value; nil is the missing colour
/// ```
public enum ChartScaleProfile: String, Hashable, Sendable, Codable, CaseIterable {
    case v1 = "chart-scales-v1"
    /// For ``DiagramProfile/rounded`` only: eight categories in the order of Apple's charts, one blue scale from quiet
    /// to strong, and blue to orange around a neutral centre. The scale colours are tokens of the profile, so they
    /// differ between the light and the dark context.
    case rounded = "chart-scales-rounded-v1"

    /// The scales made for a diagram profile. A host that stores its choice stores the name, not this answer.
    public static func recommended(for profile: DiagramProfile) -> ChartScaleProfile {
        switch profile {
        case .v1: .v1
        case .rounded: .rounded
        }
    }

    public func binding() throws -> ChartScaleBinding {
        let binding = try JSONDecoder().decode(ChartScaleBinding.self, from: Bundle.module.resourceData(rawValue))
        guard binding.id == rawValue else { throw ChartScaleError.unsupportedBinding(binding.id, version: binding.version) }
        return binding
    }
}

/// Which token or palette every chart role uses. It holds names only; ``scales(for:context:)`` resolves the colours.
public struct ChartScaleBinding: Codable, Hashable, Sendable {
    public struct Categorical: Codable, Hashable, Sendable {
        /// What a request for more categories than members does.
        public enum Overflow: String, Codable, Hashable, Sendable { case reject }
        /// In the order of the categories.
        public var members: [TokenPath]
        public var overflow: Overflow
        public var capacity: Int { members.count }
    }
    public struct Sequential: Codable, Hashable, Sendable {
        public enum Direction: String, Codable, Hashable, Sendable {
            /// The same on every background.
            case lightToDark = "light-to-dark"
            /// From close to the background to the accent: light to dark on light, dark to light on dark.
            case quietToStrong = "quiet-to-strong"
        }
        /// A palette of Swift-Color's catalogue, or a name for the colours of ``tokens``.
        public var palette: String
        public var members: Int
        /// From the lowest to the highest value.
        public var direction: Direction
        /// Colours of the theme, evenly spaced from the lowest to the highest value. The scale is a straight line
        /// between them in OKLab, given as ``members`` colours. `nil` takes the palette of the catalogue.
        public var tokens: [TokenPath]?
    }
    public struct Diverging: Codable, Hashable, Sendable {
        public var palette: String
        public var members: Int
        /// The member of the neutral centre. Lower values run towards the first member.
        public var centerIndex: Int
        /// The lowest, the neutral and the highest colour of the theme, as in ``Sequential/tokens``.
        public var tokens: [TokenPath]?
    }

    public var id: String
    public var version: Int
    public var status: String
    /// The profiles and values of the modifier `theme` that this binding was tested with.
    public var diagramProfiles: [String]
    public var themes: [String]
    public var categorical: Categorical
    public var sequential: Sequential
    public var diverging: Diverging
    /// No observation. Zero is a value and never uses it.
    public var missing: TokenPath
    /// Lines at the ticks of an axis.
    public var gridLine: TokenPath
    /// Axis lines, spokes, whiskers and other help lines that belong to the drawing and not to the scale.
    public var guideLine: TokenPath
    /// A declared reference value, such as a target or "no effect". Draw it dashed as well, colour alone does not mark it.
    public var referenceMark: TokenPath

    /// Resolves every colour, or fails. Nothing gets a substitute.
    public func scales(for profile: DiagramProfile, context: [String: String] = [:]) throws -> ChartScales {
        try scales(for: profile, context: context, resolver: profile.resolver(), palettes: .bundled())
    }

    func scales(for profile: DiagramProfile, context: [String: String], resolver: DTCGResolver, palettes: PaletteCatalog) throws -> ChartScales {
        guard ChartScaleProfile(rawValue: id) != nil, version == 1 else { throw ChartScaleError.unsupportedBinding(id, version: version) }
        guard diagramProfiles.contains(profile.rawValue) else { throw ChartScaleError.unsupportedProfile(profile.rawValue) }
        if let other = context.sorted(by: { $0.key < $1.key }).first(where: { $0.key != "theme" || !themes.contains($0.value) }) {
            throw ChartScaleError.unsupportedContext("\(other.key)=\(other.value)")
        }
        let theme = try resolver.resolveStrict(context: context)
        func color(_ path: TokenPath) throws -> RGBColor {
            guard let value = theme.color(path) else { throw ChartScaleError.unresolvedRole(path) }
            return value
        }
        func ramp(_ id: String, _ kind: ColorPalette.Kind, _ count: Int) throws -> (ColorPalette, [RGBColor]) {
            let palette: ColorPalette
            do { palette = try palettes.palette(id) } catch { throw ChartScaleError.missingPalette(id) }
            guard palette.kind == kind else { throw ChartScaleError.wrongKind(id, expected: kind.rawValue, found: palette.kind.rawValue) }
            let colors = try palette.values(in: ColorCatalog.bundled()).compactMap(\.srgb)
            guard count >= 2, palette.members.count == count, colors.count == count else { throw ChartScaleError.changedPalette(id) }
            return (palette, colors)
        }
        /// `count` colours along the tokens. Every token must be one of them, so that it appears unchanged.
        func ramp(_ id: String, _ tokens: [TokenPath], _ count: Int) throws -> [RGBColor] {
            guard tokens.count >= 2, count >= tokens.count, (count - 1).isMultiple(of: tokens.count - 1) else { throw ChartScaleError.changedPalette(id) }
            let stops = try tokens.map(color)
            return try (0..<count).map { try ChartScales.sample(stops, Double($0) / Double(count - 1)) }
        }
        guard !categorical.members.isEmpty, Set(categorical.members).count == categorical.members.count else { throw ChartScaleError.incompleteCategories }
        let low: [RGBColor], both: [RGBColor]
        if let tokens = sequential.tokens {
            low = try ramp(sequential.palette, tokens, sequential.members)
        } else {
            let (rising, colors) = try ramp(sequential.palette, .sequential, sequential.members)
            guard rising.direction == sequential.direction.rawValue else { throw ChartScaleError.changedPalette(rising.id) }
            low = colors
        }
        guard diverging.centerIndex * 2 == diverging.members - 1 else { throw ChartScaleError.changedPalette(diverging.palette) }
        if let tokens = diverging.tokens {
            // An odd number, so that the centre is a token.
            guard !tokens.count.isMultiple(of: 2) else { throw ChartScaleError.changedPalette(diverging.palette) }
            both = try ramp(diverging.palette, tokens, diverging.members)
        } else {
            let (signed, colors) = try ramp(diverging.palette, .diverging, diverging.members)
            guard signed.centerIndex == diverging.centerIndex else { throw ChartScaleError.changedPalette(signed.id) }
            both = colors
        }
        return try ChartScales(
            binding: self, diagramProfile: profile, theme: context["theme"],
            categories: categorical.members.map(color), sequentialMembers: low, divergingMembers: both,
            missing: color(missing), gridLine: color(gridLine), guideLine: color(guideLine), referenceMark: color(referenceMark)
        )
    }
}

/// Resolved chart colours of one binding, profile and context.
public struct ChartScales: Hashable, Sendable {
    public let binding: ChartScaleBinding
    public let diagramProfile: DiagramProfile
    /// The value of the modifier `theme`, `nil` for the default context.
    public let theme: String?
    public let categories: [RGBColor]
    public let sequentialMembers: [RGBColor]
    public let divergingMembers: [RGBColor]
    public let missing: RGBColor
    public let gridLine: RGBColor
    public let guideLine: RGBColor
    public let referenceMark: RGBColor

    /// The first `count` category colours in their fixed order. More than the binding has is an error; no colour repeats.
    public func categorical(count: Int) throws -> [RGBColor] {
        guard (0...categories.count).contains(count) else { throw ChartScaleError.categoricalOverflow(requested: count, capacity: categories.count) }
        return Array(categories.prefix(count))
    }

    /// Position 0 is the lowest and 1 the highest value of a sequential scale.
    public func sequential(at position: Double) throws -> RGBColor {
        guard (0...1).contains(position) else { throw ChartScaleError.positionOutOfRange }
        return try Self.sample(sequentialMembers, position)
    }

    /// Position 0 is the centre of a diverging scale, -1 its lowest and 1 its highest value.
    public func diverging(at position: Double) throws -> RGBColor {
        guard (-1...1).contains(position) else { throw ChartScaleError.positionOutOfRange }
        return try Self.sample(divergingMembers, (position + 1) / 2)
    }

    /// The colour of an observation. `nil` is no observation. A value outside the domain is an error and not the last colour.
    public func color(_ value: Double?, on domain: ChartDomain) throws -> RGBColor {
        guard let value else { return missing }
        let position = try domain.position(of: value)
        switch domain.kind {
        case .sequential: return try sequential(at: position)
        case .diverging: return try diverging(at: position)
        }
    }

    /// Everything that decides these colours, as text for a cache or render key. It contains the colours themselves,
    /// so a changed palette or token changes the key even under the same name.
    public var identity: String {
        func text(_ colors: [RGBColor]) -> String { colors.map { "\($0.red) \($0.green) \($0.blue) \($0.alpha)" }.joined(separator: ",") }
        return ["\(binding.id)/\(binding.version)", diagramProfile.rawValue, theme ?? "default", "categorical=\(text(categories))",
                "\(binding.sequential.palette)=\(text(sequentialMembers))", "\(binding.diverging.palette)=\(text(divergingMembers))",
                "missing=\(text([missing]))", "grid=\(text([gridLine]))", "guide=\(text([guideLine]))", "reference=\(text([referenceMark]))"].joined(separator: ";")
    }

    /// Evenly spaced members with straight lines between them in OKLab.
    static func sample(_ members: [RGBColor], _ t: Double) throws -> RGBColor {
        let last = Double(members.count - 1)
        // A member is itself, without the rounding of the colour space conversion.
        let index = (t * last).rounded()
        if abs(t * last - index) < 1e-12 { return members[Int(index)] }
        let gradient = try ColorGradient(stops: members.enumerated().map { .init(ColorKit.Color($1), at: Double($0) / last) })
        let c = gradient.sample(at: t).color.components(in: .srgb).map { min(1, max(0, $0)) }
        return RGBColor(red: c[0], green: c[1], blue: c[2])
    }
}

/// The range that the analysis gives to a colour scale. A style never supplies or changes it.
public struct ChartDomain: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case sequential, diverging }
    public let kind: Kind
    public let lower: Double
    public let upper: Double
    /// The neutral value of a diverging domain, `nil` for a sequential one.
    public let center: Double?

    public static func sequential(from lower: Double, to upper: Double) throws -> ChartDomain {
        guard lower.isFinite, upper.isFinite, lower < upper, (upper - lower).isFinite else { throw ChartScaleError.invalidDomain }
        return ChartDomain(kind: .sequential, lower: lower, upper: upper, center: nil)
    }

    /// The caller names the centre, for example 0 for a change or 1 for a ratio. Both sides have the same extent,
    /// so equal distances from the centre look equally strong.
    public static func diverging(around center: Double, extent: Double) throws -> ChartDomain {
        guard center.isFinite, extent.isFinite, extent > 0, (center - extent).isFinite, (center + extent).isFinite,
              center - extent < center, center < center + extent else { throw ChartScaleError.invalidDomain }
        return ChartDomain(kind: .diverging, lower: center - extent, upper: center + extent, center: center)
    }

    /// From 0 to 1 on a sequential and from -1 to 1 on a diverging domain.
    public func position(of value: Double) throws -> Double {
        guard value.isFinite else { throw ChartScaleError.invalidValue }
        guard (lower...upper).contains(value) else { throw ChartScaleError.outOfDomain(value) }
        guard let center else { return min(1, max(0, (value - lower) / (upper - lower))) }
        return min(1, max(-1, value < center ? (value - center) / (center - lower) : (value - center) / (upper - center)))
    }
}

public enum ChartScaleError: Error, Hashable, Sendable {
    /// This version of the package does not know the binding.
    case unsupportedBinding(String, version: Int)
    /// The binding was not made for this diagram profile or context.
    case unsupportedProfile(String)
    case unsupportedContext(String)
    /// The theme has no colour for a bound role.
    case unresolvedRole(TokenPath)
    case missingPalette(String)
    case wrongKind(String, expected: String, found: String)
    /// The palette has another number of colours, direction or centre than the binding says.
    case changedPalette(String)
    case incompleteCategories
    case categoricalOverflow(requested: Int, capacity: Int)
    case invalidDomain
    /// Not a finite number. No observation is `nil`.
    case invalidValue
    case outOfDomain(Double)
    case positionOutOfRange
}
