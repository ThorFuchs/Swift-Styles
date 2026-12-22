// SPDX-License-Identifier: Apache-2.0
// Moved from Swift-DesignTokens main c8b2f10. Lookups take a PortableTheme here; the
// facade adds the published overloads on Theme/TokenValue.
import ColorKit
import Foundation

/// Semantic style roles and the categorical palette order that all engines
/// share. An engine adapter maps these roles to its native options; the
/// catalogue and the tokens never do.
public struct StyleBindings: Codable, Sendable, Hashable {
    public var version: Int
    public var status: String
    /// Token paths of the typography roles every theme must define.
    public var typographyRoles: [TokenPath]
    public var palette: Palette
    /// Role name → token path, for example `label` → `component.axisLabel.typography`.
    public var roleBindings: [String: TokenPath]
    /// Inputs a theme must never restyle (swatches, data domains, …).
    public var dataProtection: [String]

    public struct Palette: Codable, Sendable, Hashable {
        public var categorical: [TokenPath]
        public var overflow: String
    }

    /// The bindings that belong to ``DTCGResolver/candidate()`` (X07B).
    public static func candidate() throws -> StyleBindings {
        try JSONDecoder().decode(StyleBindings.self, from: Bundle.module.resourceData("x07b-bindings"))
    }

    /// The token bound to a role, resolved in `theme`.
    public func value(of role: String, in theme: PortableTheme) -> PortableTokenValue? {
        roleBindings[role].flatMap { theme[$0] }
    }

    /// The categorical palette as resolved colours, in order.
    public func categoricalPalette(in theme: PortableTheme) -> [RGBColor] {
        palette.categorical.compactMap(theme.color)
    }
}
