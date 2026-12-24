// SPDX-License-Identifier: Apache-2.0
// Published API of Swift-DesignTokens main c8b2f10, kept behind the trait FontResolution:
// same cases in the same order, then `border`, which is new here. Synthesized Codable, so the JSON of
// `TokenValue.font` and every other case stays byte-identical (Golden/main-c8b2f10.txt).
#if FontResolution
import ColorKit
import Paint
import Typography

/// A resolved token value, mapped onto the foundation packages' types.
public enum TokenValue: Hashable, Sendable, Codable {
    case color(RGBColor)
    /// A length in CSS pixels (DTCG `px`).
    case dimension(Double)
    case number(Double)
    /// A font by its Swift-Fonts family id.
    case font(FontReference)
    case paint(Paint)
    /// A DTCG `fontFamily` value: the family name as written in the token.
    case fontFamily(String)
    case fontWeight(Int)
    case strokeStyle(StrokeStyle)
    case typography(TypographyStyle)
    /// A DTCG `border` value.
    case border(BorderStyle)
}

/// A theme: resolved values by token path.
public struct Theme: Hashable, Sendable, Codable {
    public var name: String
    public var values: [TokenPath: TokenValue]

    public init(name: String, values: [TokenPath: TokenValue] = [:]) {
        self.name = name
        self.values = values
    }

    public subscript(path: TokenPath) -> TokenValue? { values[path] }

    public func color(_ path: TokenPath) -> RGBColor? {
        if case .color(let value) = values[path] { return value }
        return nil
    }

    public func dimension(_ path: TokenPath) -> Double? {
        if case .dimension(let value) = values[path] { return value }
        return nil
    }

    public func number(_ path: TokenPath) -> Double? {
        if case .number(let value) = values[path] { return value }
        return nil
    }

    public func typography(_ path: TokenPath) -> TypographyStyle? {
        if case .typography(let value) = values[path] { return value }
        return nil
    }
}

// MARK: - Bridge to the portable reader (new, additive)

extension TokenValue {
    /// Every portable value has exactly one published counterpart.
    public init(_ value: PortableTokenValue) {
        switch value {
        case .color(let v): self = .color(v)
        case .dimension(let v): self = .dimension(v)
        case .number(let v): self = .number(v)
        case .paint(let v): self = .paint(v)
        case .fontFamily(let v): self = .fontFamily(v)
        case .fontWeight(let v): self = .fontWeight(v)
        case .strokeStyle(let v): self = .strokeStyle(v)
        case .typography(let v): self = .typography(v)
        case .border(let v): self = .border(v)
        }
    }

    /// The portable value; `nil` only for `.font`, which the DTCG resolver never produces.
    public var portable: PortableTokenValue? {
        switch self {
        case .color(let v): .color(v)
        case .dimension(let v): .dimension(v)
        case .number(let v): .number(v)
        case .font: nil
        case .paint(let v): .paint(v)
        case .fontFamily(let v): .fontFamily(v)
        case .fontWeight(let v): .fontWeight(v)
        case .strokeStyle(let v): .strokeStyle(v)
        case .typography(let v): .typography(v)
        case .border(let v): .border(v)
        }
    }
}

extension Theme {
    public init(_ theme: PortableTheme) {
        self.init(name: theme.name, values: theme.values.mapValues(TokenValue.init))
    }
}

extension DTCGResolver {
    /// The published entry point, unchanged: the one resolver in DesignTokensCore,
    /// lifted into `Theme`. No second resolution path exists.
    public func resolve(context: [String: String] = [:]) throws -> Theme {
        Theme(try resolvePortable(context: context))
    }
}

extension StyleBindings {
    /// The token bound to a role, resolved in `theme`.
    public func value(of role: String, in theme: Theme) -> TokenValue? {
        roleBindings[role].flatMap { theme[$0] }
    }

    /// The categorical palette as resolved colours, in order.
    public func categoricalPalette(in theme: Theme) -> [RGBColor] {
        palette.categorical.compactMap(theme.color)
    }

    /// The shape that `theme` gives to diagrams, as ``shape(in:)-(PortableTheme)`` reads it.
    public func shape(in theme: Theme) throws -> DiagramShape {
        try shape(in: PortableTheme(name: theme.name, values: theme.values.compactMapValues(\.portable)))
    }
}
#endif
