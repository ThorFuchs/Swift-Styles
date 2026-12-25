// SPDX-License-Identifier: Apache-2.0
// The palettes and the plain or gradient backgrounds of a style project as the studios show them, and
// the edits that add, change and remove them. Every new color becomes a DTCG token of its own, below
// the name of its palette or background. Each edit is one undo step.
import DesignTokensCore
import DocumentStyles
import Foundation

/// The palettes and color backgrounds of a project.
public struct PaletteStudio: Equatable, Sendable {
    /// The most palettes and backgrounds a theme holds.
    public static let maximumPalettes = 8
    public static let maximumFills = 24

    /// A color of a palette or background and the token it comes from.
    public struct Color: Equatable, Sendable {
        public var token: TokenPath
        /// The resolved values, or `nil` when the token is missing or not an sRGB color.
        public var swatch: StudioSwatch?
    }

    public struct Palette: Equatable, Sendable, Identifiable {
        /// The name in the resources, such as `palette.series`. Styles refer to it.
        public var id: String
        public var label: String
        public var colors: [Color]
        public var swatches: [StudioSwatch] { colors.compactMap(\.swatch) }
    }

    /// A plain background, or a gradient from left to right when `end` is set.
    public struct Fill: Equatable, Sendable, Identifiable {
        /// The name in the resources, such as `surface.header`.
        public var id: String
        public var label: String
        public var start: Color
        public var end: Color?
    }

    public var palettes: [Palette]
    public var fills: [Fill]

    public init(_ sources: StyleProjectSources) {
        let tokens = StudioTokens(sources)
        func color(_ path: TokenPath) -> Color {
            let light = tokens.hex(path, .light), dark = tokens.hex(path, .dark)
            let swatch = light.flatMap { light in
                dark.map { StudioSwatch(name: tokens[path]?.summary ?? "", light: light, dark: $0) }
            }
            return Color(token: path, swatch: swatch)
        }
        palettes = sources.bindings("palettes", PaletteBinding.self).map { id, binding in
            Palette(id: id, label: binding.label ?? id, colors: binding.colors.map(color))
        }
        fills = sources.bindings("fills", FillBinding.self).map { id, binding in
            Fill(id: id, label: binding.label ?? id, start: color(binding.color), end: binding.secondary.map(color))
        }
    }

    public func palette(_ id: String) -> Palette? { palettes.first { $0.id == id } }
    public func fill(_ id: String) -> Fill? { fills.first { $0.id == id } }
}

extension StudioTokens {
    /// The sRGB hex of a color token in a mode, following aliases.
    public func hex(_ path: TokenPath, _ mode: ThemeMode) -> String? {
        var path = path
        var seen: Set<TokenPath> = []
        while seen.insert(path).inserted {
            guard let token = self[path], token.kind == .color, let slot = token.slots[mode] else { return nil }
            guard let alias = slot.alias else { return StudioColor.hex(of: slot.value) }
            path = alias
        }
        return nil
    }
}

extension StyleProjectDraft {
    /// The palettes and color backgrounds of the current sources.
    public var paletteStudio: PaletteStudio { PaletteStudio(sources) }

    // MARK: Palettes

    /// Adds a palette with a token for each color and returns its name. Assign it to a role with
    /// ``setRoleProperty(_:for:to:)`` and the property `palette`.
    @discardableResult
    public mutating func addPalette(_ label: String, _ swatches: [StudioSwatch]) throws -> String {
        let label = try Self.label(label)
        try Self.requireCount(swatches.count)
        guard paletteStudio.palettes.count < PaletteStudio.maximumPalettes else {
            throw StudioEditError.tooMany("palettes", limit: PaletteStudio.maximumPalettes)
        }
        let id = sources.freeName("palette", label)
        try record { sources in
            var paths: [TokenPath] = []
            for (index, swatch) in swatches.enumerated() {
                paths.append(try sources.insertColor("\(id).\(index + 1)", swatch))
            }
            try sources.addResource("palettes", id, PaletteBinding(colors: paths, label: label))
        }
        return id
    }

    public mutating func setPaletteLabel(_ id: String, _ label: String) throws {
        let label = try Self.label(label)
        try editPalette(id) { $1.label = label }
    }

    /// Adds a color with a token of its own at the end.
    public mutating func addPaletteColor(_ id: String, _ swatch: StudioSwatch) throws {
        try editPalette(id) { sources, palette in
            try Self.requireCount(palette.colors.count + 1)
            palette.colors.append(try sources.insertColor(sources.freeColor(below: id), swatch))
        }
    }

    /// Adds a color token that the style already has. A change of the token changes the palette too.
    public mutating func addPaletteColor(_ id: String, token: TokenPath) throws {
        guard studioTokens[token]?.kind == .color else { throw StudioEditError.notAColor(token.description) }
        try editPalette(id) { _, palette in
            try Self.requireCount(palette.colors.count + 1)
            palette.colors.append(token)
        }
    }

    /// Removes a color. Its token goes too when it belongs to the palette and nothing else uses it.
    public mutating func removePaletteColor(_ id: String, at index: Int) throws {
        try editPalette(id) { _, palette in
            guard palette.colors.indices.contains(index) else { throw StudioEditError.notFound("\(id).\(index + 1)") }
            try Self.requireCount(palette.colors.count - 1)
            palette.colors.remove(at: index)
        }
    }

    /// Moves a color to another place. The first color is used first.
    public mutating func movePaletteColor(_ id: String, from index: Int, to target: Int) throws {
        try editPalette(id) { _, palette in
            guard palette.colors.indices.contains(index), palette.colors.indices.contains(target) else {
                throw StudioEditError.notFound("\(id).\(index + 1)")
            }
            palette.colors.insert(palette.colors.remove(at: index), at: target)
        }
    }

    /// Replaces all colors and keeps the name, so that every role with this palette shows the new ones.
    public mutating func replacePalette(_ id: String, _ swatches: [StudioSwatch]) throws {
        try Self.requireCount(swatches.count)
        try editPalette(id) { sources, palette in
            palette.colors = []
            for swatch in swatches {
                palette.colors.append(try sources.insertColor(sources.freeColor(below: id), swatch))
            }
        }
    }

    /// Removes a palette that no style uses.
    public mutating func removePalette(_ id: String) throws {
        try removeResource("palettes", id)
    }

    private mutating func editPalette(
        _ id: String, _ change: (inout StyleProjectSources, inout PaletteBinding) throws -> Void
    ) throws {
        guard let old = sources.bindings("palettes", PaletteBinding.self).first(where: { $0.id == id })?.binding else {
            throw StudioEditError.notFound(id)
        }
        try record { sources in
            var binding = old
            try change(&sources, &binding)
            try sources.updateResource("palettes", id, binding, members: ["colors", "label"])
            for token in Set(old.colors).subtracting(binding.colors) { try sources.removeUnused(token, below: id) }
        }
    }

    // MARK: Backgrounds

    /// Adds a plain background, or a gradient from left to right, and returns its name. Assign it to
    /// a role with the property `surface`.
    @discardableResult
    public mutating func addFill(_ label: String, start: StudioSwatch, end: StudioSwatch? = nil) throws -> String {
        let label = try Self.label(label)
        guard paletteStudio.fills.count < PaletteStudio.maximumFills else {
            throw StudioEditError.tooMany("backgrounds", limit: PaletteStudio.maximumFills)
        }
        let id = sources.freeName("surface", label)
        try record { sources in
            let first = try sources.insertColor("\(id).start", start)
            let second = try end.map { try sources.insertColor("\(id).end", $0) }
            try sources.addResource("fills", id, FillBinding(color: first, secondary: second, label: label))
        }
        return id
    }

    public mutating func setFillLabel(_ id: String, _ label: String) throws {
        let label = try Self.label(label)
        try editFill(id) { $1.label = label }
    }

    /// Gives a background other colors, each with a token of its own. Without `end` it is plain.
    public mutating func replaceFill(_ id: String, start: StudioSwatch, end: StudioSwatch?) throws {
        try editFill(id) { sources, fill in
            fill.color = try sources.insertColor(sources.freeColor(below: id), start)
            fill.secondary = try end.map { try sources.insertColor(sources.freeColor(below: id), $0) }
        }
    }

    /// Makes a plain background a gradient, or gives the gradient another end. `nil` makes it plain.
    public mutating func setFillEnd(_ id: String, _ end: StudioSwatch?) throws {
        try editFill(id) { sources, fill in
            fill.secondary = try end.map { try sources.insertColor(sources.freeColor(below: id), $0) }
        }
    }

    /// Swaps both colors of a gradient. A plain background stays as it is.
    public mutating func reverseFill(_ id: String) throws {
        try editFill(id) { _, fill in
            guard let end = fill.secondary else { return }
            fill.secondary = fill.color
            fill.color = end
        }
    }

    /// Removes a background that no style uses.
    public mutating func removeFill(_ id: String) throws {
        try removeResource("fills", id)
    }

    private mutating func editFill(
        _ id: String, _ change: (inout StyleProjectSources, inout FillBinding) throws -> Void
    ) throws {
        guard let old = sources.bindings("fills", FillBinding.self).first(where: { $0.id == id })?.binding else {
            throw StudioEditError.notFound(id)
        }
        try record { sources in
            var binding = old
            try change(&sources, &binding)
            try sources.updateResource("fills", id, binding, members: ["color", "secondary", "label"])
            let kept = [binding.color, binding.secondary]
            for token in [old.color, old.secondary].compactMap({ $0 }) where !kept.contains(token) {
                try sources.removeUnused(token, below: id)
            }
        }
    }

    // MARK: Shared

    private mutating func removeResource(_ table: String, _ id: String) throws {
        guard sources.resources[table]?[id] != nil else { throw StudioEditError.notFound(id) }
        let users = sources.styles(using: id, as: table == "palettes" ? "palette" : "surface")
        guard users.isEmpty else { throw StudioEditError.inUse(id, by: users) }
        try record { sources in
            let tokens = sources.colors(of: id, in: table)
            sources.resources = sources.resources.removing([table, id])
            sources.styles = sources.styles.removing(["resourceNames", id])
            let list = table == "palettes" ? "palettes" : "surfaces"
            if let listed = sources.styles["library"]?[list]?.arrayValue {
                try sources.styles.set(["library", list], to: .array(listed.filter { $0.stringValue != id }))
            }
            for token in tokens { try sources.removeUnused(token, below: id) }
        }
    }

    private static func label(_ text: String) throws -> String {
        let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(label.count) else { throw StudioEditError.invalidName(text) }
        return label
    }

    private static func requireCount(_ count: Int) throws {
        guard ColorHarmony.counts.contains(count) else { throw StudioEditError.paletteSize(count) }
    }
}

// MARK: - The source documents

extension StyleProjectSources {
    /// The readable entries of a resource table by name. The compile reports an entry that isn't readable.
    func bindings<Binding: Decodable>(_ table: String, _: Binding.Type) -> [(id: String, binding: Binding)] {
        (resources[table]?.objectValue ?? [:]).sorted { $0.key < $1.key }.compactMap { id, value in
            (try? JSONDecoder().decode(Binding.self, from: JSONEncoder().encode(value))).map { (id, $0) }
        }
    }

    fileprivate func colors(of id: String, in table: String) -> [TokenPath] {
        if table == "palettes" { return bindings(table, PaletteBinding.self).first { $0.id == id }?.binding.colors ?? [] }
        let fill = bindings(table, FillBinding.self).first { $0.id == id }?.binding
        return [fill?.color, fill?.secondary].compactMap { $0 }
    }

    /// The styles whose `property` is this resource.
    fileprivate func styles(using id: String, as property: String) -> [String] {
        (styles["styles"]?.objectValue ?? [:]).filter { $0.value[property]?.stringValue == id }.keys.sorted()
    }

    /// `group.label` in lowercase ASCII, with a number when a resource or token has the name.
    fileprivate func freeName(_ group: String, _ label: String) -> String {
        let folded = label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let parts = folded.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let slug = String(parts.joined(separator: "-").prefix(40))
        let base = "\(group).\(slug.isEmpty ? "unnamed" : slug)"
        let tables = ["fonts", "families", "paints", "fills", "borders", "palettes"]
        func free(_ name: String) -> Bool {
            tables.allSatisfy { resources[$0]?[name] == nil } && styles["resourceNames"]?[name] == nil && isFree(name)
        }
        if free(base) { return base }
        var number = 2
        while !free("\(base)-\(number)") { number += 1 }
        return "\(base)-\(number)"
    }

    /// The path of a new color below a palette or background.
    fileprivate func freeColor(below id: String) -> String {
        var number = 1
        while !isFree("\(id).\(number)") { number += 1 }
        return "\(id).\(number)"
    }

    /// Every token tree of the resolver: the sources of the sets and of the contexts.
    private var trees: [[String]] {
        var found: [[String]] = []
        for (set, entry) in resolver["sets"]?.objectValue ?? [:] {
            found += (entry["sources"]?.arrayValue ?? []).indices.map { ["sets", set, "sources", "\($0)"] }
        }
        for (modifier, entry) in resolver["modifiers"]?.objectValue ?? [:] {
            for (context, list) in entry["contexts"]?.objectValue ?? [:] {
                found += (list.arrayValue ?? []).indices.map { ["modifiers", modifier, "contexts", context, "\($0)"] }
            }
        }
        return found
    }

    /// Whether no token has this path, lies below it or stands in the way of it.
    private func isFree(_ path: String) -> Bool {
        let components = TokenPath(path).components
        return trees.allSatisfy { tree in
            guard var node = StyleProjectDraft.navigate(resolver, tree) else { return true }
            for name in components {
                if node["$value"] != nil { return false }
                guard let child = node[name] else { return true }
                node = child
            }
            return false
        }
    }

    /// Adds a color token with a value for each mode: light in the base set, dark in its context.
    fileprivate mutating func insertColor(_ path: String, _ swatch: StudioSwatch) throws -> TokenPath {
        let swatch = try swatch.normalized()
        func token(_ hex: String) -> JSONValue {
            var members: [String: JSONValue] = ["$type": .string("color"), "$value": StudioColor.token(hex)]
            if !swatch.name.isEmpty { members["$description"] = .string(swatch.name) }
            return .object(members)
        }
        let order = (resolver["resolutionOrder"]?.arrayValue ?? []).compactMap { $0["$ref"]?.stringValue }
        let sets = resolver["sets"]?.objectValue ?? [:]
        guard let set = order.compactMap({ $0.hasPrefix("#/sets/") ? String($0.dropFirst(7)) : nil }).first(where: { sets[$0] != nil })
        else { throw StudioEditError.notFound("sets") }
        try insert(token(swatch.light), at: TokenPath(path).components, inSourcesAt: ["sets", set, "sources"])
        let axis = StudioTokens(self).axis
        let dark = ["modifiers", axis, "contexts", "dark"]
        if StyleProjectDraft.navigate(resolver, dark)?.arrayValue != nil {
            try insert(token(swatch.dark), at: TokenPath(path).components, inSourcesAt: dark)
        } else if swatch.light != swatch.dark {
            throw StudioEditError.noDarkMode
        }
        return TokenPath(path)
    }

    /// Adds a token to the last tree of a list that is written out here, or to a new one.
    private mutating func insert(_ token: JSONValue, at path: [String], inSourcesAt list: [String]) throws {
        var sources = StyleProjectDraft.navigate(resolver, list)?.arrayValue ?? []
        let index = sources.lastIndex { $0.objectValue != nil && $0["$ref"] == nil } ?? sources.endIndex
        if index == sources.endIndex { sources.append(.object([:])) }
        sources[index] = sources[index].inserting(token, at: path[...])
        try resolver.set(list, to: .array(sources))
    }

    /// Adds a resource, names it for the theme and lists it when the style lists its resources.
    fileprivate mutating func addResource(_ table: String, _ id: String, _ binding: some Encodable) throws {
        var entries = resources[table]?.objectValue ?? [:]
        entries[id] = try JSONValue(data: JSONEncoder().encode(binding))
        try resources.set([table], to: .object(entries))
        try styles.set(["format"], to: .string(StyleSheetDocument.extendedFormat))
        let studio = try RoleStudio(self)
        if styles["resourceNames"] == nil { try styles.set(["resourceNames"], to: .object([:])) }
        try styles.nameResource(id, studio: studio)
        if styles["library"] != nil {
            let list = table == "palettes" ? "palettes" : "surfaces"
            try styles.set(["library", list], to: .array((styles["library"]?[list]?.arrayValue ?? []) + [.string(id)]))
        }
    }

    /// Writes the members an edit may change. Others, which a newer version may have added, stay.
    fileprivate mutating func updateResource(_ table: String, _ id: String, _ binding: some Encodable, members: [String]) throws {
        let value = try JSONValue(data: JSONEncoder().encode(binding))
        var entry = resources[table]?[id]?.objectValue ?? [:]
        for name in members { entry[name] = value[name] }
        try resources.set([table, id], to: .object(entry))
    }

    /// Removes a color token below `id` that nothing refers to any more.
    fileprivate mutating func removeUnused(_ token: TokenPath, below id: String) throws {
        let path = token.description
        guard path.hasPrefix(id + "."), ![resolver, resources, styles].contains(where: { $0.mentions(path) }) else { return }
        for tree in trees {
            guard let node = StyleProjectDraft.navigate(resolver, tree) else { continue }
            let list = Array(tree.dropLast())
            guard var sources = StyleProjectDraft.navigate(resolver, list)?.arrayValue, let index = Int(tree.last!) else { continue }
            sources[index] = node.removing(token.components, pruning: true)
            try resolver.set(list, to: .array(sources))
        }
        styles = styles.removing(["resourceNames", path])
    }
}

extension JSONValue {
    fileprivate func inserting(_ value: JSONValue, at path: ArraySlice<String>) -> JSONValue {
        guard let first = path.first else { return value }
        var members = objectValue ?? [:]
        members[first] = (members[first] ?? .object([:])).inserting(value, at: path.dropFirst())
        return .object(members)
    }

    /// Without the member at `path`; `pruning` also drops the groups that this leaves empty.
    fileprivate func removing(_ path: [String], pruning: Bool = false) -> JSONValue {
        guard case .object(var members) = self, let first = path.first, let child = members[first] else { return self }
        let rest = child.removing(Array(path.dropFirst()), pruning: pruning)
        members[first] = path.count == 1 || (pruning && rest == .object([:])) ? nil : rest
        return .object(members)
    }

    /// Whether a value refers to this token, by path or as an alias.
    fileprivate func mentions(_ path: String) -> Bool {
        switch self {
        case .string(let text): text == path || text == "{\(path)}"
        case .array(let items): items.contains { $0.mentions(path) }
        case .object(let members): members.values.contains { $0.mentions(path) }
        default: false
        }
    }
}
