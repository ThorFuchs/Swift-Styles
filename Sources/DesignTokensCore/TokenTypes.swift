// SPDX-License-Identifier: Apache-2.0
// Moved from Swift-DesignTokens main c8b2f10 (TokenValue.swift): the value types
// that need neither Typography nor a font provider. `BorderStyle` is new here.
import ColorKit
import Foundation

/// A dot-separated DTCG token path, for example `color.accent` or `font.body`.
public struct TokenPath: Hashable, Sendable, Codable, CustomStringConvertible, ExpressibleByStringLiteral {
    public var components: [String]

    public init(_ string: String) {
        components = string.split(separator: ".").map(String.init)
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public var description: String { components.joined(separator: ".") }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// The DTCG `strokeStyle` keywords the resolver accepts.
public enum StrokeStyle: String, Hashable, Sendable, Codable, CaseIterable {
    case solid, dashed, dotted
}

/// A resolved DTCG `border` composite.
public struct BorderStyle: Hashable, Sendable, Codable {
    public var color: RGBColor
    /// Line width in CSS pixels.
    public var width: Double
    public var style: StrokeStyle

    public init(color: RGBColor, width: Double, style: StrokeStyle) {
        self.color = color
        self.width = width
        self.style = style
    }
}

/// A resolved DTCG `typography` composite.
public struct TypographyStyle: Hashable, Sendable, Codable {
    /// The family name as the token gives it, for example `Liberation Sans`.
    public var fontFamily: String
    /// Font size in CSS pixels.
    public var fontSize: Double
    /// CSS weight, 1–1000.
    public var fontWeight: Int
    /// Letter spacing in CSS pixels.
    public var letterSpacing: Double
    /// Line height as a multiple of the font size.
    public var lineHeight: Double

    public init(fontFamily: String, fontSize: Double, fontWeight: Int, letterSpacing: Double = 0, lineHeight: Double) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.letterSpacing = letterSpacing
        self.lineHeight = lineHeight
    }
}
