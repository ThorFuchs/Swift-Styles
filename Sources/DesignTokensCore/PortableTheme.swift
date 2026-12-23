// SPDX-License-Identifier: Apache-2.0
// New in the probe: the value set the DTCG resolver can produce, without the
// `font(FontReference)` case. Its own name, so `TokenValue` keeps exactly one
// meaning and encoding wherever it exists (only in the DesignTokens facade).
import ColorKit
import Paint

/// A resolved token value that needs no font provider. A DTCG `fontFamily`
/// stays the family name as written; nothing looks it up.
public enum PortableTokenValue: Hashable, Sendable, Codable {
    case color(RGBColor)
    /// A length in CSS pixels (DTCG `px`).
    case dimension(Double)
    case number(Double)
    case paint(Paint)
    /// A DTCG `fontFamily` value: the family name as written in the token.
    case fontFamily(String)
    case fontWeight(Int)
    case strokeStyle(StrokeStyle)
    case typography(TypographyStyle)
    case border(BorderStyle)
}

/// Resolved portable values by token path.
public struct PortableTheme: Hashable, Sendable, Codable {
    public var name: String
    public var values: [TokenPath: PortableTokenValue]

    public init(name: String, values: [TokenPath: PortableTokenValue] = [:]) {
        self.name = name
        self.values = values
    }

    public subscript(path: TokenPath) -> PortableTokenValue? { values[path] }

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

    public func border(_ path: TokenPath) -> BorderStyle? {
        if case .border(let value) = values[path] { return value }
        return nil
    }

    /// The family display name of a `fontFamily` or `typography` token.
    public func fontFamily(_ path: TokenPath) -> String? {
        switch values[path] {
        case .fontFamily(let name): return name
        case .typography(let style): return style.fontFamily
        default: return nil
        }
    }
}
