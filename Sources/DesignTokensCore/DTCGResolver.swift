// SPDX-License-Identifier: Apache-2.0
// The one DTCG resolver, moved from Swift-DesignTokens main c8b2f10 (DTCGResolver.swift).
// Changes: it yields PortableTokenValue/PortableTheme, `resolve(context:)` is named
// `resolvePortable(context:)` here (the facade keeps `resolve(context:) -> Theme` on top of
// it), the CT-D01 typography candidate from PR #6 is bundled, and `border` tokens are read.
import ColorKit
import Foundation

/// A bounded resolver for DTCG 2025.10 resolver documents.
///
/// Supported: local `#/sets/…` and `#/modifiers/…` references in
/// `resolutionOrder`, explicit `$type` on every token, whole-token overrides
/// that keep their type, alias values of the form `{path.to.token}` with
/// cycle and type checks, and the token types `color` (sRGB), `dimension`
/// (px), `number`, `fontFamily`, `fontWeight`, `strokeStyle` (keywords
/// `solid`, `dashed` and `dotted`), `typography` and `border`. Everything else is rejected rather than approximated. This
/// is not a full DTCG implementation.
///
/// ```swift
/// let theme = try DTCGResolver.candidate().resolvePortable(context: ["theme": "midnight"])
/// let roles = try StyleBindings.candidate()
/// theme.color(roles.roleBindings["background"]!)   // #222D36
/// ```
public struct DTCGResolver: Sendable {
    public let document: JSONValue

    public init(document: JSONValue) {
        self.document = document
    }

    /// Parses a resolver document from UTF-8 JSON.
    public init(data: Data) throws {
        self.init(document: try JSONValue(data: data))
    }

    /// The bundled candidate resolver (X07B) with the `theme` modifier and
    /// its contexts `editorial` (default) and `midnight`.
    public static func candidate() throws -> DTCGResolver {
        try DTCGResolver(data: Bundle.module.resourceData("x07b-resolver"))
    }

    /// CT-D01 candidate theme (Swift-DesignTokens PR #6) on Source Sans 3 and Cascadia Mono:
    /// `font.body`, `font.emphasis`, `font.code` and component label aliases. Portable: its
    /// `fontFamily` values are display names; the font binding lives in the facade.
    public static func typographyCandidate() throws -> DTCGResolver {
        try DTCGResolver(data: Bundle.module.resourceData("ct-d01-typography"))
    }

    /// The foundation scale of Swift-Graphics-Design (DTCG 2025.10, paths verbatim): font sizes, spacing,
    /// stroke, marker and radius dimensions, family display names, font roles, weights and six
    /// typography composites. 75 tokens.
    ///
    /// - Parameter colors: A DTCG token source with the concrete colours (`color.named.*`,
    ///   `color.ramp.*`). With it the ten semantic colour aliases (`color.semantic.*`) are added and
    ///   resolved against it, with a `mode` modifier: `light` (default) is the Graphics-Design definition,
    ///   `dark` uses other ramp steps. Concrete colour values belong to the colour provider, so none is bundled.
    public static func foundation(colors: JSONValue? = nil) throws -> DTCGResolver {
        let document = try JSONValue(data: Bundle.module.resourceData("foundation-resolver"))
        guard let colors, case .object(var root) = document, case .object(var sets)? = root["sets"],
              case .object(var foundation)? = sets["foundation"], let scale = foundation["sources"]?.arrayValue else {
            return DTCGResolver(document: document)
        }
        let semantic = try JSONValue(data: Bundle.module.resourceData("foundation-semantic-colors"))
        let dark = try JSONValue(data: Bundle.module.resourceData("foundation-semantic-dark"))
        foundation["sources"] = .array([colors] + scale + [semantic])
        sets["foundation"] = .object(foundation)
        root["sets"] = .object(sets)
        // Light is the unchanged default; dark points the same ten roles at other ramp steps.
        root["modifiers"] = .object(["mode": .object([
            "default": .string("light"),
            "contexts": .object(["light": .array([]), "dark": .array([dark])]),
        ])])
        root["resolutionOrder"] = .array((root["resolutionOrder"]?.arrayValue ?? []) + [.object(["$ref": .string("#/modifiers/mode")])])
        return DTCGResolver(document: .object(root))
    }

    /// The foundation with Swift-Color's bundled catalogue as its colour source: all 414 Graphics-Design
    /// paths (329 concrete colours under `color.named` and `color.ramp`, 75 scale tokens, 10 semantic
    /// roles) and the `mode` modifier. Works offline.
    public static func foundationWithColorCatalog() throws -> DTCGResolver {
        try foundation(colors: JSONValue(data: ColorCatalog.bundledDTCGData()))
    }

    /// Modifier name → available context names.
    public var modifiers: [String: [String]] {
        (document["modifiers"]?.objectValue ?? [:]).mapValues { ($0["contexts"]?.objectValue ?? [:]).keys.sorted() }
    }

    /// Merges sets and modifier contexts in `resolutionOrder`, then resolves
    /// every alias. A modifier absent from `context` uses its `default`.
    ///
    /// The theme is named after the chosen contexts, for example
    /// `theme=midnight`.
    ///
    /// `pxPerRem` lets `rem` dimensions be read and converts them to CSS px with this base. Without it a
    /// `rem` dimension is refused, because the portable value is in px.
    public func resolvePortable(context: [String: String] = [:], pxPerRem: Double? = nil) throws -> PortableTheme {
        if let pxPerRem, !(pxPerRem.isFinite && pxPerRem > 0) {
            throw DesignTokenError.invalidValue("pxPerRem", "a positive finite base")
        }
        let known = Set(modifiers.keys)
        if let unknown = context.keys.sorted().first(where: { !known.contains($0) }) {
            throw DesignTokenError.unknownContext(unknown)
        }
        guard let order = document["resolutionOrder"]?.arrayValue else {
            throw DesignTokenError.unsupported("resolutionOrder missing")
        }
        var raw: [String: RawToken] = [:]
        var chosen: [String] = []
        for item in order {
            guard let members = item.objectValue, members.count == 1, let ref = members["$ref"]?.stringValue else {
                throw DesignTokenError.unsupported("only local $ref entries in resolutionOrder")
            }
            let parts = ref.split(separator: "/").map(String.init)
            guard parts.count == 3, parts[0] == "#", let entry = document[parts[1]]?[parts[2]] else {
                throw DesignTokenError.unsupported("invalid resolver reference \(ref)")
            }
            let sources: [JSONValue]
            switch parts[1] {
            case "sets":
                sources = entry["sources"]?.arrayValue ?? []
            case "modifiers":
                let name = parts[2]
                guard let selected = context[name] ?? entry["default"]?.stringValue else {
                    throw DesignTokenError.unknownContext(name)
                }
                guard let contextSources = entry["contexts"]?[selected]?.arrayValue else {
                    throw DesignTokenError.unknownContext("\(name)=\(selected)")
                }
                chosen.append("\(name)=\(selected)")
                sources = contextSources
            default:
                throw DesignTokenError.unsupported("invalid resolver target \(ref)")
            }
            for source in sources {
                for (path, token) in try Self.flatten(source, prefix: "", inheritedType: nil) {
                    if let existing = raw[path], existing.type != token.type {
                        throw DesignTokenError.typeChangingOverride(path)
                    }
                    raw[path] = token
                }
            }
        }
        var state = Resolution(raw: raw, pxPerRem: pxPerRem)
        for path in raw.keys.sorted() {
            _ = try state.token(path, stack: [], expected: nil)
        }
        var values: [TokenPath: PortableTokenValue] = [:]
        for (path, value) in state.cache {
            values[TokenPath(path)] = value
        }
        return PortableTheme(name: chosen.joined(separator: ","), values: values)
    }

    /// Members that describe a token or group without changing its value.
    static let descriptiveMembers: Set<String> = ["$description", "$extensions"]

    /// The profile a resolver document declares. DTCG 2025.10 resolver documents must state
    /// `"version": "2025.10"`. The bundled X07B and older widget sources carry no version and
    /// are read only in the explicit legacy profile.
    public enum Profile: String, Sendable, Codable, Hashable {
        case resolver2025_10 = "dtcg-resolver/2025.10"
        case legacyUnversioned = "legacy-unversioned"
    }

    /// The declared profile, or an error for any other version.
    public func profile() throws -> Profile {
        switch document["version"] {
        case nil: return .legacyUnversioned
        case .string("2025.10")?: return .resolver2025_10
        case let other?: throw DesignTokenError.unsupported("resolver version \(other.stringValue ?? "\(other)")")
        }
    }

    /// Resolves a document that declares DTCG 2025.10. An unversioned legacy document is refused.
    public func resolveStrict(context: [String: String] = [:], pxPerRem: Double? = nil) throws -> PortableTheme {
        guard try profile() == .resolver2025_10 else {
            throw DesignTokenError.unsupported("resolver version missing; only the legacy profile reads it")
        }
        return try resolvePortable(context: context, pxPerRem: pxPerRem)
    }

    private static func flatten(_ node: JSONValue, prefix: String, inheritedType: String?) throws -> [(String, RawToken)] {
        guard let members = node.objectValue else { throw DesignTokenError.unsupported("token or group required at \(prefix)") }
        var out: [(String, RawToken)] = []
        // A group's `$type` applies to every token below it that names no type of its own (DTCG 2025.10).
        let groupType: String?
        if let declared = members["$type"] {
            guard let type = declared.stringValue else { throw DesignTokenError.unsupported("group $type at \(prefix)") }
            groupType = type
        } else {
            groupType = inheritedType
        }
        for (name, value) in members.sorted(by: { $0.key < $1.key }) {
            // Descriptive metadata is kept in the source document and ignored here. Other group
            // properties (such as `$extends`) stay unsupported.
            if name.hasPrefix("$") {
                if Self.descriptiveMembers.contains(name) || name == "$type" { continue }
                throw DesignTokenError.unsupported("group metadata \(name) at \(prefix)")
            }
            let path = prefix.isEmpty ? name : "\(prefix).\(name)"
            guard let fields = value.objectValue else { throw DesignTokenError.unsupported("token or group required at \(path)") }
            if let tokenValue = fields["$value"] {
                let keys = Set(fields.keys).subtracting(Self.descriptiveMembers.union(["$deprecated"]))
                guard keys == ["$type", "$value"] || keys == ["$value"],
                      let type = fields["$type"] != nil ? fields["$type"]?.stringValue : groupType else {
                    throw DesignTokenError.unsupported("token fields other than $type/$value, or no type, at \(path)")
                }
                out.append((path, RawToken(type: type, value: tokenValue)))
            } else {
                out += try flatten(value, prefix: path, inheritedType: groupType)
            }
        }
        return out
    }
}

public enum DesignTokenError: Error, Equatable, Sendable {
    case missingAlias(String)
    case aliasCycle(String)
    case typeMismatch(String)
    case typeChangingOverride(String)
    case unknownContext(String)
    case invalidValue(String, String)
    case unsupported(String)
    case missingResource(String)
}

private struct RawToken {
    var type: String
    var value: JSONValue
}

private struct Resolution {
    let raw: [String: RawToken]
    let pxPerRem: Double?
    var cache: [String: PortableTokenValue] = [:]

    static let typographyParts: [(String, String)] = [
        ("fontFamily", "fontFamily"), ("fontSize", "dimension"), ("fontWeight", "fontWeight"),
        ("letterSpacing", "dimension"), ("lineHeight", "number"),
    ]

    static let borderParts: [(String, String)] = [("color", "color"), ("width", "dimension"), ("style", "strokeStyle")]

    /// The parts of a composite token, each an alias or a literal.
    mutating func composite(_ value: JSONValue, _ names: [(String, String)], path: String, stack: [String])
        throws -> [String: PortableTokenValue]
    {
        guard let parts = value.objectValue, Set(parts.keys) == Set(names.map(\.0)) else {
            throw DesignTokenError.invalidValue(path, "needs \(names.map(\.0).joined(separator: ", "))")
        }
        var values: [String: PortableTokenValue] = [:]
        for (key, type) in names {
            let part = parts[key]!
            if let alias = Self.alias(part) {
                values[key] = try token(alias, stack: stack + [path], expected: type)
            } else {
                values[key] = try Self.literal(part, type: type, path: "\(path).\(key)", pxPerRem: pxPerRem)
            }
        }
        return values
    }

    mutating func token(_ path: String, stack: [String], expected: String?) throws -> PortableTokenValue {
        guard let entry = raw[path] else { throw DesignTokenError.missingAlias(path) }
        if stack.contains(path) { throw DesignTokenError.aliasCycle(path) }
        if let expected, expected != entry.type { throw DesignTokenError.typeMismatch(path) }
        if let cached = cache[path] { return cached }
        let resolved: PortableTokenValue
        if let alias = Self.alias(entry.value) {
            resolved = try token(alias, stack: stack + [path], expected: entry.type)
        } else if entry.type == "typography" {
            let values = try composite(entry.value, Self.typographyParts, path: path, stack: stack)
            guard case .fontFamily(let family) = values["fontFamily"],
                  case .dimension(let size) = values["fontSize"],
                  case .fontWeight(let weight) = values["fontWeight"],
                  case .dimension(let spacing) = values["letterSpacing"],
                  case .number(let lineHeight) = values["lineHeight"] else {
                throw DesignTokenError.invalidValue(path, "typography components")
            }
            resolved = .typography(TypographyStyle(fontFamily: family, fontSize: size, fontWeight: weight,
                                                   letterSpacing: spacing, lineHeight: lineHeight))
        } else if entry.type == "border" {
            let values = try composite(entry.value, Self.borderParts, path: path, stack: stack)
            guard case .color(let color) = values["color"], case .dimension(let width) = values["width"],
                  case .strokeStyle(let style) = values["style"] else {
                throw DesignTokenError.invalidValue(path, "border components")
            }
            resolved = .border(BorderStyle(color: color, width: width, style: style))
        } else {
            resolved = try Self.literal(entry.value, type: entry.type, path: path, pxPerRem: pxPerRem)
        }
        cache[path] = resolved
        return resolved
    }

    static func alias(_ value: JSONValue) -> String? {
        guard let text = value.stringValue, text.count > 2, text.first == "{", text.last == "}" else { return nil }
        let inner = text.dropFirst().dropLast()
        return inner.contains("{") || inner.contains("}") ? nil : String(inner)
    }

    static func literal(_ value: JSONValue, type: String, path: String, pxPerRem: Double?) throws -> PortableTokenValue {
        func finite(_ v: JSONValue?) -> Double? { v?.numberValue.flatMap { $0.isFinite ? $0 : nil } }
        switch type {
        case "color":
            // DTCG 2025.10 allows an optional `hex` fallback next to the components; the
            // components stay authoritative.
            guard let fields = value.objectValue,
                  Set(fields.keys).subtracting(["hex"]) == ["colorSpace", "components", "alpha"],
                  fields["colorSpace"]?.stringValue == "srgb",
                  let components = fields["components"]?.arrayValue?.compactMap({ finite($0) }), components.count == 3,
                  let alpha = finite(fields["alpha"]),
                  (components + [alpha]).allSatisfy({ (0...1).contains($0) }) else {
                throw DesignTokenError.invalidValue(path, "only sRGB components and alpha in 0…1")
            }
            return .color(RGBColor(red: components[0], green: components[1], blue: components[2], alpha: alpha))
        case "dimension":
            guard let fields = value.objectValue, Set(fields.keys) == ["value", "unit"],
                  let amount = finite(fields["value"]), amount >= 0 else {
                throw DesignTokenError.invalidValue(path, "nonnegative finite value and unit")
            }
            switch fields["unit"]?.stringValue {
            case "px": return .dimension(amount)
            case "rem":
                guard let pxPerRem else { throw DesignTokenError.invalidValue(path, "rem needs a px-per-rem base") }
                return .dimension(amount * pxPerRem)
            default: throw DesignTokenError.invalidValue(path, "unit px or rem")
            }
        case "number":
            guard let number = finite(value) else { throw DesignTokenError.invalidValue(path, "finite number") }
            return .number(number)
        case "fontFamily":
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -"))
            guard let name = value.stringValue, !name.isEmpty,
                  name.unicodeScalars.allSatisfy({ $0.isASCII && allowed.contains($0) }) else {
                throw DesignTokenError.invalidValue(path, "font family name")
            }
            return .fontFamily(name)
        case "fontWeight":
            guard let weight = finite(value), weight.rounded() == weight, (1...1000).contains(weight) else {
                throw DesignTokenError.invalidValue(path, "integer weight 1…1000")
            }
            return .fontWeight(Int(weight))
        case "strokeStyle":
            guard let name = value.stringValue, let style = StrokeStyle(rawValue: name) else {
                throw DesignTokenError.invalidValue(path, "solid, dashed or dotted")
            }
            return .strokeStyle(style)
        default:
            throw DesignTokenError.unsupported("token type \(type) at \(path)")
        }
    }
}

extension Bundle {
    package func resourceData(_ name: String) throws -> Data {
        guard let url = url(forResource: name, withExtension: "json", subdirectory: "TokenData")
            ?? url(forResource: name, withExtension: "json") else {
            throw DesignTokenError.missingResource("\(name).json")
        }
        return try Data(contentsOf: url)
    }
}
