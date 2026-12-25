// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

/// How a style shapes the marks and nodes of a diagram. All lengths are CSS pixels.
///
/// A profile without shape roles, such as ``DiagramProfile/v1``, gives ``plain``: a renderer then draws as it
/// did before shapes existed. The style never changes data. A renderer keeps the ends of a mark on their values and
/// takes a gap out of the inside of the marks.
///
/// ```swift
/// let profile = DiagramProfile.rounded
/// let shape = try profile.styleBindings().shape(in: profile.resolver().resolveStrict())
/// shape.markRadius                       // 8
/// shape.gradientStart(for: categories[0]) // the upper colour of a filled mark, nil without a gradient
/// ```
public struct DiagramShape: Hashable, Sendable {
    /// The box of a node in a graph.
    public struct Node: Hashable, Sendable {
        public var radius: Double
        /// 0 draws no border.
        public var borderWidth: Double
        public var fill: RGBColor

        public init(radius: Double, borderWidth: Double, fill: RGBColor) {
            self.radius = radius
            self.borderWidth = borderWidth
            self.fill = fill
        }
    }

    /// Corners of bars, cells, sectors and legend swatches.
    public var markRadius: Double
    /// Between marks that touch, such as the pieces of a stack.
    public var markGap: Double
    /// How far the upper end of a filled mark moves towards white, from 0 to 1. Only for colours of categories and
    /// single measures. A colour that stands for a number stays flat, or it would no longer match its scale.
    public var markGradient: Double
    /// `nil` leaves nodes to the renderer.
    public var node: Node?

    public init(markRadius: Double, markGap: Double, markGradient: Double, node: Node?) {
        self.markRadius = markRadius
        self.markGap = markGap
        self.markGradient = markGradient
        self.node = node
    }

    public static let plain = DiagramShape(markRadius: 0, markGap: 0, markGradient: 0, node: nil)

    /// The colour at the upper end of a mark whose lower end has `color`: a mix with white in sRGB, so that every
    /// renderer gets the same one. `nil` without a gradient.
    public func gradientStart(for color: RGBColor) -> RGBColor? {
        guard markGradient > 0 else { return nil }
        func lift(_ value: Double) -> Double { value + (1 - value) * markGradient }
        return RGBColor(red: lift(color.red), green: lift(color.green), blue: lift(color.blue), alpha: color.alpha)
    }
}

extension StyleBindings {
    /// The shape that `theme` gives to diagrams. Without any shape role it is ``DiagramShape/plain``.
    ///
    /// - Throws: ``DesignTokenError/invalidValue(_:_:)`` when only some of the mark or node roles are bound, a bound
    ///   token is missing or of another type, or a value is out of range.
    public func shape(in theme: PortableTheme) throws -> DiagramShape {
        func any(_ roles: [String]) -> Bool { roles.contains { roleBindings[$0] != nil } }
        func bound(_ role: String) throws -> TokenPath {
            guard let path = roleBindings[role] else { throw DesignTokenError.invalidValue(role, "role is not bound") }
            return path
        }
        func number(_ role: String, _ read: (TokenPath) -> Double?, _ range: ClosedRange<Double>) throws -> Double {
            let path = try bound(role)
            guard let value = read(path), range.contains(value) else { throw DesignTokenError.invalidValue(path.description, role) }
            return value
        }
        let lengths = 0...1_000.0
        var shape = DiagramShape.plain
        if any(["markRadius", "markGap", "markGradient"]) {
            shape.markRadius = try number("markRadius", theme.dimension, lengths)
            shape.markGap = try number("markGap", theme.dimension, lengths)
            shape.markGradient = try number("markGradient", theme.number, 0...1)
        }
        if any(["nodeRadius", "nodeBorderWidth", "nodeFill"]) {
            let path = try bound("nodeFill")
            guard let fill = theme.color(path) else { throw DesignTokenError.invalidValue(path.description, "nodeFill") }
            shape.node = try .init(radius: number("nodeRadius", theme.dimension, lengths),
                                   borderWidth: number("nodeBorderWidth", theme.dimension, lengths), fill: fill)
        }
        return shape
    }
}

extension StyleBindings {
    /// The colour of words on a filled mark or node of the colour `fill`, such as a value inside a bar.
    ///
    /// The role `markLabelColor` decides, white in ``DiagramProfile/rounded``, as long as it reaches the contrast of
    /// `markLabelContrast` on `fill`. Otherwise, and in a profile without these roles, it is the stronger of the text
    /// colour and the background. On a gradient, pass the colour behind the words.
    ///
    /// - Throws: ``DesignTokenError/invalidValue(_:_:)`` when only one of the two roles is bound, or a bound token is
    ///   missing, of another type or out of range.
    public func markLabelColor(on fill: RGBColor, in theme: PortableTheme) throws -> RGBColor {
        func color(_ role: String) throws -> RGBColor {
            guard let path = roleBindings[role] else { throw DesignTokenError.invalidValue(role, "role is not bound") }
            guard let value = theme.color(path) else { throw DesignTokenError.invalidValue(path.description, role) }
            return value
        }
        func contrast(_ color: RGBColor) -> Double { ColorDifference.contrastRatio(ColorKit.Color(color), ColorKit.Color(fill)) }
        if roleBindings["markLabelColor"] != nil || roleBindings["markLabelContrast"] != nil {
            let preferred = try color("markLabelColor")
            guard let path = roleBindings["markLabelContrast"] else { throw DesignTokenError.invalidValue("markLabelContrast", "role is not bound") }
            guard let least = theme.number(path), (1...21).contains(least) else { throw DesignTokenError.invalidValue(path.description, "markLabelContrast") }
            if contrast(preferred) >= least { return preferred }
        }
        let ink = try color("labelColor"), paper = try color("background")
        return contrast(ink) >= contrast(paper) ? ink : paper
    }
}
