// SPDX-License-Identifier: Apache-2.0
// The token view the Color and Scale studios edit: every token of the resolver with the place
// each mode writes to, so an edit never lands in a set the user did not see.
import DesignTokensCore
import DocumentStyles
import Foundation

/// One token as the studios list it.
public struct StudioToken: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable {
        case color, dimension, typography, number, border, other
    }

    /// Where an edit for one mode goes: the base sets (shared by both modes) or a mode context.
    public struct Slot: Equatable, Sendable {
        /// The mode context, such as `dark`; `nil` is the base sets.
        public var context: String?
        /// The raw `$value` there, which may be an alias such as `{color.ink}`.
        public var value: JSONValue
        public var alias: TokenPath? {
            guard let text = value.stringValue, text.hasPrefix("{"), text.hasSuffix("}") else { return nil }
            return TokenPath(String(text.dropFirst().dropLast()))
        }
    }

    public var id: String { path.description }
    public var path: TokenPath
    public var kind: Kind
    public var summary: String?
    public var slots: [ThemeMode: Slot]
    /// One value for light and dark: an edit changes both.
    public var isShared: Bool { slots.values.allSatisfy { $0.context == nil } }
}

/// The tokens of a project, grouped for the studios.
public struct StudioTokens: Equatable, Sendable {
    /// The modifier that carries light and dark, `mode` or `appearance`.
    public var axis: String
    public var tokens: [StudioToken]

    public var colors: [StudioToken] { tokens.filter { $0.kind == .color } }
    /// Dimensions and typography sizes: the scale of the project.
    public var scale: [StudioToken] { tokens.filter { $0.kind == .dimension || $0.kind == .typography } }

    public subscript(path: TokenPath) -> StudioToken? { tokens.first { $0.path == path } }

    public init(_ sources: StyleProjectSources) {
        let resolver = sources.resolver
        axis = ["mode", "appearance"].first { resolver["modifiers"]?[$0] != nil } ?? "mode"
        var base: [TokenPath: (StudioToken.Kind, String?, JSONValue)] = [:]
        var order: [TokenPath] = []
        for (_, set) in (resolver["sets"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
            for source in set["sources"]?.arrayValue ?? [] {
                Self.walk(source, []) { path, kind, summary, value in
                    if base[path] == nil { order.append(path) }
                    base[path] = (kind, summary, value)
                }
            }
        }
        var contexts: [ThemeMode: [TokenPath: (StudioToken.Kind, String?, JSONValue)]] = [:]
        for (mode, name) in [(ThemeMode.light, "light"), (.dark, "dark")] {
            for source in resolver["modifiers"]?[axis]?["contexts"]?[name]?.arrayValue ?? [] {
                Self.walk(source, []) { path, kind, summary, value in
                    if base[path] == nil && contexts[.light]?[path] == nil && contexts[.dark]?[path] == nil
                        && !order.contains(path) { order.append(path) }
                    contexts[mode, default: [:]][path] = (kind, summary, value)
                }
            }
        }
        tokens = order.map { path in
            var slots: [ThemeMode: StudioToken.Slot] = [:]
            var kind = StudioToken.Kind.other
            var summary: String?
            for (mode, name) in [(ThemeMode.light, "light"), (.dark, "dark")] {
                if let entry = contexts[mode]?[path] {
                    slots[mode] = .init(context: name, value: entry.2)
                    kind = entry.0
                    summary = summary ?? entry.1
                } else if let entry = base[path] {
                    slots[mode] = .init(context: nil, value: entry.2)
                    kind = entry.0
                    summary = summary ?? entry.1
                }
            }
            return StudioToken(path: path, kind: kind, summary: summary, slots: slots)
        }
    }

    private static func walk(_ node: JSONValue, _ prefix: [String], type inherited: String? = nil,
                             _ found: (TokenPath, StudioToken.Kind, String?, JSONValue) -> Void) {
        guard case .object(let members) = node else { return }
        // A group's `$type` applies below it, as in the resolver.
        let type = members["$type"]?.stringValue ?? inherited
        if let value = members["$value"] {
            let kind = type.flatMap(StudioToken.Kind.init(rawValue:)) ?? .other
            found(TokenPath(prefix.joined(separator: ".")), kind, members["$description"]?.stringValue, value)
            return
        }
        for (key, child) in members.sorted(by: { $0.key < $1.key }) where !key.hasPrefix("$") {
            walk(child, prefix + [key], type: type, found)
        }
    }
}

public enum StudioEditError: Error, Equatable, Sendable {
    case notAColor(String)
    case invalidHex(String)
    case notADimension(String)
    case invalidValue(String)
    /// The slot is an alias; edit the token it points to.
    case alias(of: String)
    /// A palette or background needs a name of 1 to 60 characters.
    case invalidName(String)
    /// A palette has 2 to 16 colors.
    case paletteSize(Int)
    /// The theme holds no more of these.
    case tooMany(String, limit: Int)
    /// A style still uses the palette or background.
    case inUse(String, by: [String])
    case notFound(String)
    /// The style has no dark mode that could hold the second value.
    case noDarkMode
}

extension StyleProjectDraft {
    /// The token view of the current sources.
    public var studioTokens: StudioTokens { StudioTokens(sources) }

    private func slot(_ path: TokenPath, _ mode: ThemeMode, kind: StudioToken.Kind) throws -> (StudioTokens, StudioToken.Slot) {
        let view = studioTokens
        guard let token = view[path], token.kind == kind, let slot = token.slots[mode] else {
            throw kind == .color ? StudioEditError.notAColor(path.description) : StudioEditError.notADimension(path.description)
        }
        if let alias = slot.alias { throw StudioEditError.alias(of: alias.description) }
        return (view, slot)
    }

    /// Sets an sRGB color for one mode. A token shared by both modes changes in both; the studio says so.
    public mutating func setColor(_ path: TokenPath, mode: ThemeMode, hex: String) throws {
        let (view, slot) = try slot(path, mode, kind: .color)
        guard let rgb = StudioColor.components(hex) else { throw StudioEditError.invalidHex(hex) }
        let value = StudioColor.token(StudioColor.hex(rgb))
        try setToken(path, context: slot.context.map { (view.axis, $0) }, value: value)
    }

    /// Sets a dimension for one mode and keeps its unit.
    public mutating func setDimension(_ path: TokenPath, mode: ThemeMode, value: Double) throws {
        let (view, slot) = try slot(path, mode, kind: .dimension)
        guard value.isFinite, value >= 0 else { throw StudioEditError.invalidValue("\(value)") }
        let unit = slot.value["unit"]?.stringValue ?? "px"
        try setToken(path, context: slot.context.map { (view.axis, $0) },
                     value: .object(["unit": .string(unit), "value": .number(value)]))
    }

    /// Sets the font size of a typography token for one mode and keeps its unit.
    public mutating func setFontSize(_ path: TokenPath, mode: ThemeMode, value: Double) throws {
        let (view, slot) = try slot(path, mode, kind: .typography)
        guard value.isFinite, value > 0 else { throw StudioEditError.invalidValue("\(value)") }
        let unit = slot.value["fontSize"]?["unit"]?.stringValue ?? "px"
        try setTypography(path, "fontSize", value: .object(["unit": .string(unit), "value": .number(value)]),
                          context: slot.context.map { (view.axis, $0) })
    }

    /// Sets the line height (a factor) of a typography token for one mode.
    public mutating func setLineHeight(_ path: TokenPath, mode: ThemeMode, value: Double) throws {
        let (view, slot) = try slot(path, mode, kind: .typography)
        guard value.isFinite, value > 0 else { throw StudioEditError.invalidValue("\(value)") }
        try setTypography(path, "lineHeight", value: .number(value), context: slot.context.map { (view.axis, $0) })
    }
}

/// sRGB helpers for the color studio: parsing, hex and WCAG contrast.
public enum StudioColor {
    public static func components(_ hex: String) -> [Double]? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return [Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255]
    }

    public static func hex(_ rgb: [Double]) -> String {
        "#" + rgb.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }

    /// The DTCG value of an opaque sRGB color.
    static func token(_ hex: String) -> JSONValue {
        let rgb = components(hex) ?? [0, 0, 0]
        return .object([
            "colorSpace": .string("srgb"),
            "components": .array(rgb.map { .number(($0 * 1_000_000).rounded() / 1_000_000) }),
            "alpha": .number(1),
            "hex": .string(self.hex(rgb)),
        ])
    }

    /// The hex a token value carries, or the one computed from its sRGB components.
    public static func hex(of value: JSONValue) -> String? {
        if let hex = value["hex"]?.stringValue { return hex.uppercased() }
        guard value["colorSpace"]?.stringValue == "srgb",
              let parts = value["components"]?.arrayValue?.compactMap(\.numberValue), parts.count == 3 else { return nil }
        return hex(parts)
    }

    public static func contrast(_ a: String, _ b: String) -> Double? {
        guard let x = components(a), let y = components(b) else { return nil }
        func luminance(_ c: [Double]) -> Double {
            let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        let (la, lb) = (luminance(x), luminance(y))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
