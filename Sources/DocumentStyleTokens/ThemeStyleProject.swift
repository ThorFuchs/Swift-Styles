// SPDX-License-Identifier: Apache-2.0
// A StyleTheme as the three source documents of a style project, so that a theme from before
// `StyleDocument` opens in the same studios. Every resource becomes a token under a path of its
// own, every role a style of its own. The compiled project styles a document exactly as the theme:
// resource IDs, units, kinds, labels and unused resources stay. A color alias stays an alias in the
// tokens; the compiled theme holds its value.
import DesignTokensCore
import DocumentStyles
import Foundation

extension StyleProjectSources {
    /// The style project of a valid theme.
    public init(theme: StyleTheme) throws {
        let theme = try theme.validated()
        var builder = ThemeProjectBuilder(theme)
        self = try builder.build()
    }
}

private struct ThemeProjectBuilder {
    let theme: StyleTheme
    var base: [String: JSONValue] = [:]
    var dark: [String: JSONValue] = [:]
    var names: [String: String] = [:]
    /// Resource ID → token path or selector.
    var keys: [String: String] = [:]
    var resources = StyleResourceBindings()

    init(_ theme: StyleTheme) { self.theme = theme }

    /// The token path or selector of a resource: its group and its name without the separators of paths.
    mutating func key(_ id: String) -> String {
        if let known = keys[id] { return known }
        let parts = id.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let name = parts.count > 1 ? parts[1] : ""
        let flat = parts[0] + "." + (name.isEmpty ? "unnamed" : String(name.map { $0 == "." || $0 == "/" ? "-" : $0 }))
        var key = flat
        var number = 2
        while names[key] != nil {
            key = "\(flat)-\(number)"
            number += 1
        }
        names[key] = name
        keys[id] = key
        return key
    }

    mutating func insert(_ path: String, type: String, _ value: JSONValue, dark darkValue: JSONValue? = nil, label: String? = nil) {
        func leaf(_ value: JSONValue) -> JSONValue {
            var members: [String: JSONValue] = ["$type": .string(type), "$value": value]
            if let label { members["$description"] = .string(label) }
            return .object(members)
        }
        let parts = path.split(separator: ".").map(String.init)
        func put(_ tree: inout [String: JSONValue], _ keys: ArraySlice<String>, _ value: JSONValue) {
            guard let first = keys.first else { return }
            if keys.count == 1 {
                tree[first] = value
            } else {
                var child = tree[first]?.objectValue ?? [:]
                put(&child, keys.dropFirst(), value)
                tree[first] = .object(child)
            }
        }
        put(&base, parts[...], leaf(value))
        if let darkValue { put(&dark, parts[...], leaf(darkValue)) }
    }

    static func color(_ hex: String) throws -> JSONValue {
        guard let rgb = ThemeHex.rgb(hex) else { throw StyleThemeError.invalidColor(hex) }
        let components = [(rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF].map { JSONValue.number(Double($0) / 255) }
        return .object(["colorSpace": .string("srgb"), "components": .array(components), "alpha": .number(1), "hex": .string(hex)])
    }

    /// Whether a family name can be a DTCG `fontFamily` token of the resolver.
    static func isTokenFamily(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || $0 == " " || $0 == "-" || ("0"..."9").contains($0))
        }
    }

    mutating func addTokens() throws {
        for color in theme.colors { _ = key(color.id) }
        for color in theme.colors {
            if let alias = color.alias {
                insert(key(color.id), type: "color", .string("{\(key(alias))}"), label: color.label)
            } else {
                insert(key(color.id), type: "color", try Self.color(color.light), dark: try Self.color(color.dark), label: color.label)
            }
        }
        for font in theme.fonts {
            let key = key(font.id)
            if Self.isTokenFamily(font.family) {
                insert(key, type: "fontFamily", .string(font.family), label: font.label)
                resources.families[key] = FontFamilyBinding(token: TokenPath(key), generic: font.generic, label: font.label)
            } else {
                resources.families[key] = FontFamilyBinding(family: font.family, generic: font.generic, label: font.label)
            }
        }
        for scale in theme.scales {
            let key = key(scale.id)
            if scale.unit == .ratio {
                insert(key, type: "number", .number(scale.value), label: scale.label)
            } else {
                insert(key, type: "dimension",
                       .object(["value": .number(scale.value), "unit": .string(scale.unit.rawValue)]), label: scale.label)
            }
        }
        for surface in theme.surfaces {
            let key = key(surface.id)
            let first = "\(key).start"
            insert(first, type: "color", try Self.color(surface.light), dark: try Self.color(surface.dark))
            var binding = FillBinding(color: TokenPath(first), label: surface.label)
            if surface.light != surface.lightSecondary || surface.dark != surface.darkSecondary {
                let second = "\(key).end"
                insert(second, type: "color", try Self.color(surface.lightSecondary), dark: try Self.color(surface.darkSecondary))
                binding.secondary = TokenPath(second)
            }
            resources.fills[key] = binding
        }
        for palette in theme.palettes {
            let key = key(palette.id)
            var paths: [TokenPath] = []
            for (index, colors) in zip(palette.light, palette.dark).enumerated() {
                let path = "\(key).\(index + 1)"
                insert(path, type: "color", try Self.color(colors.0), dark: try Self.color(colors.1))
                paths.append(TokenPath(path))
            }
            resources.palettes[key] = PaletteBinding(colors: paths, label: palette.label)
        }
    }

    /// The path of a length of zero, which no theme scale holds.
    mutating func zero() -> String {
        let id = "scale/#zero"
        if let known = keys[id] { return known }
        var path = "scale.none"
        while names[path] != nil { path += "-0" }
        var name = "none"
        let taken = Set(theme.scales.map(\.id))
        while taken.contains("scale/\(name)") { name += "-0" }
        names[path] = name
        keys[id] = path
        insert(path, type: "dimension", .object(["value": .number(0), "unit": .string("px")]), label: "None")
        return path
    }

    mutating func path(_ ref: String?) -> StyleField<TokenPath> {
        ref.map { .value(TokenPath(key($0))) } ?? .inherit
    }

    mutating func length(_ binding: StyleSpacingBinding?) -> StyleField<TokenPath> {
        switch binding {
        case nil: .inherit
        case .zero: .value(TokenPath(zero()))
        case .token(let ref): path(ref)
        }
    }

    mutating func border(_ binding: StyleBorderBinding?) -> StyleField<TokenPath> {
        guard let binding else { return .inherit }
        let name: String
        let value: BorderBinding
        switch binding {
        case .zero:
            name = "border.none"
            value = BorderBinding(width: TokenPath(zero()), color: TokenPath(key("color/ink")), style: .solid)
        case .line(let width, let color, let style):
            let parts = [key(width), key(color)].map { $0.split(separator: ".").dropFirst().joined(separator: "-") }
            name = "border.\(parts[0])-\(parts[1])-\(style.rawValue)"
            value = BorderBinding(width: TokenPath(key(width)), color: TokenPath(key(color)), style: style)
        }
        if let known = resources.borders.first(where: { $0.value == value })?.key { return .value(TokenPath(known)) }
        var free = name
        var number = 2
        while resources.borders[free] != nil {
            free = "\(name)-\(number)"
            number += 1
        }
        resources.borders[free] = value
        return .value(TokenPath(free))
    }

    mutating func definition(_ style: ThemeRoleStyle) -> StyleDefinition {
        func field<Value>(_ value: Value?) -> StyleField<Value> { value.map { .value($0) } ?? .inherit }
        var out = StyleDefinition()
        out.font = field(style.fontRef.map { key($0) })
        out.foreground = path(style.foregroundRef)
        out.size = path(style.sizeRef)
        out.surface = field(style.surfaceRef.map { key($0) })
        out.palette = field(style.paletteRef.map { key($0) })
        out.marker = field(style.marker)
        out.weight = field(style.text?.weight)
        out.slant = field(style.text?.slant)
        out.decoration = field(style.text?.decoration)
        if let layout = style.layout {
            out.leading = path(layout.leadingRef)
            out.measure = path(layout.measureRef)
            out.alignment = field(layout.alignment)
            out.firstLineIndent = length(layout.firstLineIndent)
            out.spaceBefore = length(layout.before)
            out.spaceAfter = length(layout.after)
            out.indent = length(layout.indent)
            out.itemSpacing = length(layout.itemSpacing)
            out.markerPosition = field(layout.markerPosition)
        }
        if let box = style.box {
            out.paddingBlock = length(box.paddingBlock)
            out.paddingInline = length(box.paddingInline)
            out.radius = length(box.radius)
            if let line = box.borderTop, box.borderEnd == line, box.borderBottom == line, box.borderStart == line {
                out.border = border(line)
            } else {
                out.borderTop = border(box.borderTop)
                out.borderEnd = border(box.borderEnd)
                out.borderBottom = border(box.borderBottom)
                out.borderStart = border(box.borderStart)
            }
        }
        return out
    }

    mutating func build() throws -> StyleProjectSources {
        try addTokens()
        var styles: [String: StyleDefinition] = [:]
        var assignments: [String: String] = [:]
        for style in theme.styles where style.role != .paper {
            let name = String(style.role.rawValue.map { $0 == "." ? "-" : $0 })
            styles[name] = definition(style)
            assignments[style.role.rawValue] = name
        }
        func paths(_ kind: ThemeScaleKind) -> [TokenPath] {
            theme.scales.filter { $0.kind == kind }.map { TokenPath(key($0.id)) }
        }
        let library = StyleSheetDocument.Library(
            colors: theme.colors.map { TokenPath(key($0.id)) }, sizes: paths(.typeSize), spacings: paths(.spacing),
            leadings: paths(.leading), measures: paths(.measure), fonts: theme.fonts.map { key($0.id) },
            surfaces: theme.surfaces.map { key($0.id) }, palettes: theme.palettes.map { key($0.id) })
        let sheet = StyleSheetDocument(
            format: StyleSheetDocument.extendedFormat, name: theme.name, profile: "document", resourceNames: names,
            styles: styles, paper: StyleSheetDocument.Paper(background: TokenPath(key("color/paper"))), assignments: assignments,
            targets: StyleSheetDocument.Targets(
                css: .init(pxPerRem: 16, units: "source"), typst: .init(ptPerPx: 0.75), paintFallback: nil),
            library: library)
        let resolver = JSONValue.object([
            "$schema": .string("https://www.designtokens.org/schemas/2025.10/resolver.json"),
            "version": .string("2025.10"),
            "name": .string(theme.name),
            "sets": .object(["theme": .object(["sources": .array([.object(base)])])]),
            "modifiers": .object(["mode": .object([
                "default": .string("light"),
                "contexts": .object(["light": .array([]), "dark": .array([.object(dark)])]),
            ])]),
            "resolutionOrder": .array([.object(["$ref": .string("#/sets/theme")]), .object(["$ref": .string("#/modifiers/mode")])]),
        ])
        let encoder = JSONEncoder()
        return StyleProjectSources(
            resolver: resolver, resources: try JSONValue(data: encoder.encode(resources)),
            styles: try JSONValue(data: encoder.encode(sheet)))
    }
}
