// SPDX-License-Identifier: Apache-2.0
// A StyleTheme as a DTCG 2025.10 resolver document, and back without loss.
//
// Colors, surface tones and palette entries become `color` tokens (light in the base set, dark in the
// `dark` context of a `mode` modifier); fonts become `fontFamily` tokens; type sizes, spacing and measures
// become `dimension` tokens in their own unit, leading a `number`. Token paths follow the resource IDs:
// `color/paper` is `color.paper`. Everything else of the theme (roles, labels, fallbacks, identity) travels
// unchanged in `$extensions`, so a theme read back is equal to the one written, and edits made to the
// token values in another DTCG tool come back into the theme.
import DesignTokensCore
import DocumentStyles
import Foundation

public enum StyleThemeDTCG {
    public static let extensionKey = "com.swift-styles.theme"

    public enum Failure: Error, Equatable, Sendable {
        /// A resource ID that cannot be a token path (a segment with `.`, `{`, `}` or a leading `$`).
        case unrepresentableID(String)
        case invalidColor(String, String)
        case missingExtension
        case missingToken(String)
        /// Two resources whose IDs map to the same token path.
        case duplicatePath(String)
    }

    /// The token path of a resource ID; `nil` when it cannot be one.
    public static func path(_ id: String) -> String? {
        let segments = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !segments.isEmpty, segments.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("$")
            && !$0.contains(".") && !$0.contains("{") && !$0.contains("}") }) else { return nil }
        return segments.joined(separator: ".")
    }

    /// The resolver document of `theme`.
    public static func export(_ theme: StyleTheme) throws -> JSONValue {
        var base: [String: JSONValue] = [:]
        var dark: [String: JSONValue] = [:]
        var used = Set<String>()
        func place(_ id: String, suffix: [String] = []) throws -> [String] {
            guard let path = path(id) else { throw Failure.unrepresentableID(id) }
            let keys = path.split(separator: ".").map(String.init) + suffix
            let joined = keys.joined(separator: ".")
            guard used.insert(joined).inserted else { throw Failure.duplicatePath(joined) }
            return keys
        }
        for font in theme.fonts {
            insert(&base, try place(font.id), token("fontFamily", .string(font.family)))
        }
        for color in theme.colors {
            let keys = try place(color.id)
            if let alias = color.alias {
                guard let target = path(alias) else { throw Failure.unrepresentableID(alias) }
                insert(&base, keys, token("color", .string("{\(target)}")))
            } else {
                insert(&base, keys, token("color", try colorValue(color.light, color.id)))
                insert(&dark, keys, token("color", try colorValue(color.dark, color.id)))
            }
        }
        for surface in theme.surfaces {
            for (name, light, darkValue) in [("primary", surface.light, surface.dark),
                                             ("secondary", surface.lightSecondary, surface.darkSecondary)] {
                let keys = try place(surface.id, suffix: [name])
                insert(&base, keys, token("color", try colorValue(light, surface.id)))
                insert(&dark, keys, token("color", try colorValue(darkValue, surface.id)))
            }
        }
        for palette in theme.palettes {
            for (index, value) in palette.light.enumerated() {
                insert(&base, try place(palette.id, suffix: ["\(index)"]), token("color", try colorValue(value, palette.id)))
            }
            for (index, value) in palette.dark.enumerated() {
                let keys = (path(palette.id) ?? palette.id).split(separator: ".").map(String.init) + ["\(index)"]
                if index >= palette.light.count { used.insert(keys.joined(separator: ".")) }
                insert(&dark, keys, token("color", try colorValue(value, palette.id)))
            }
        }
        for scale in theme.scales {
            let keys = try place(scale.id)
            switch scale.unit {
            case .ratio: insert(&base, keys, token("number", .number(scale.value)))
            case .px, .rem:
                insert(&base, keys, token("dimension", .object(["value": .number(scale.value), "unit": .string(scale.unit.rawValue)])))
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let themeJSON = try JSONValue(data: encoder.encode(theme))
        return .object([
            "$schema": .string("https://www.designtokens.org/schemas/2025.10/resolver.json"),
            "version": .string("2025.10"),
            "name": .string(theme.name),
            "sets": .object(["theme": .object(["sources": .array([.object(base)])])]),
            "modifiers": .object(["mode": .object([
                "default": .string("light"),
                "contexts": .object(["light": .array([]), "dark": .array([.object(dark)])]),
            ])]),
            "resolutionOrder": .array([.object(["$ref": .string("#/sets/theme")]), .object(["$ref": .string("#/modifiers/mode")])]),
            "$extensions": .object([extensionKey: themeJSON]),
        ])
    }

    /// The theme of a document written by `export`, with the token values as they are now.
    public static func `import`(_ document: JSONValue) throws -> StyleTheme {
        guard let stored = document["$extensions"]?[extensionKey] else { throw Failure.missingExtension }
        var theme = try JSONDecoder().decode(StyleTheme.self, from: JSONEncoder().encode(stored))
        let base = document["sets"]?["theme"]?["sources"]?.arrayValue?.first ?? .object([:])
        let dark = document["modifiers"]?["mode"]?["contexts"]?["dark"]?.arrayValue?.first ?? .object([:])
        func value(_ source: JSONValue, _ id: String, _ suffix: [String] = []) throws -> JSONValue {
            let keys = (path(id) ?? id).split(separator: ".").map(String.init) + suffix
            var node: JSONValue? = source
            for key in keys { node = node?[key] }
            guard let found = node?["$value"] else { throw Failure.missingToken((keys).joined(separator: ".")) }
            return found
        }
        func hex(_ value: JSONValue, _ id: String) throws -> String {
            if let text = value["hex"]?.stringValue { return text }
            guard let c = value["components"]?.arrayValue?.compactMap(\.numberValue), c.count == 3 else {
                throw Failure.invalidColor(id, "no hex and no sRGB components")
            }
            return "#" + c.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        }
        for index in theme.fonts.indices {
            if let family = try value(base, theme.fonts[index].id).stringValue { theme.fonts[index].family = family }
        }
        for index in theme.colors.indices where theme.colors[index].alias == nil {
            let id = theme.colors[index].id
            theme.colors[index].light = try hex(value(base, id), id)
            theme.colors[index].dark = try hex(value(dark, id), id)
        }
        for index in theme.surfaces.indices {
            let id = theme.surfaces[index].id
            theme.surfaces[index].light = try hex(value(base, id, ["primary"]), id)
            theme.surfaces[index].lightSecondary = try hex(value(base, id, ["secondary"]), id)
            theme.surfaces[index].dark = try hex(value(dark, id, ["primary"]), id)
            theme.surfaces[index].darkSecondary = try hex(value(dark, id, ["secondary"]), id)
        }
        for index in theme.palettes.indices {
            let id = theme.palettes[index].id
            theme.palettes[index].light = try theme.palettes[index].light.indices.map { try hex(value(base, id, ["\($0)"]), id) }
            theme.palettes[index].dark = try theme.palettes[index].dark.indices.map { try hex(value(dark, id, ["\($0)"]), id) }
        }
        for index in theme.scales.indices {
            let raw = try value(base, theme.scales[index].id)
            if let number = raw.numberValue ?? raw["value"]?.numberValue { theme.scales[index].value = number }
        }
        return theme
    }

    private static func token(_ type: String, _ value: JSONValue) -> JSONValue {
        .object(["$type": .string(type), "$value": value])
    }

    /// DTCG sRGB components with the theme's own text kept as the `hex` fallback.
    private static func colorValue(_ text: String, _ id: String) throws -> JSONValue {
        guard let rgb = ThemeHex.rgb(text) else { throw Failure.invalidColor(id, text) }
        let components = [(rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF].map { JSONValue.number(Double($0) / 255) }
        return .object(["colorSpace": .string("srgb"), "components": .array(components), "alpha": .number(1), "hex": .string(text)])
    }

    private static func insert(_ tree: inout [String: JSONValue], _ keys: [String], _ leaf: JSONValue) {
        guard let first = keys.first else { return }
        if keys.count == 1 {
            tree[first] = leaf
            return
        }
        var child = tree[first]?.objectValue ?? [:]
        insert(&child, Array(keys.dropFirst()), leaf)
        tree[first] = .object(child)
    }
}
