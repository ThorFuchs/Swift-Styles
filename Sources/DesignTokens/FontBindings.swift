// SPDX-License-Identifier: Apache-2.0
// CT-D01 font bindings from Swift-DesignTokens PR #6 (9ab3771), behind the trait
// FontResolution. Changes: `#if FontResolution`; the typography candidate theme moved
// to DesignTokensCore (portable resource). FontBinding stays a typed Typography query
// plus slope; weight and size come from the token.
#if FontResolution
// CT-D01: typed binding from a typography token role to a Swift-Fonts semantic
// selector or family ID, resolved through Swift-Typography's public FaceResolver.
// The DTCG `fontFamily` display label is kept as written and never parsed as a
// selector. No font inventory, path, URL or platform family lookup lives here.
import Foundation
import Typography

/// The font a typography role binds to: an explicitly tagged Typography query
/// plus the true slope. Weight and size come from the typography token itself.
public struct FontBinding: Hashable, Sendable, Codable {
    public var query: FontQuery
    public var slope: FontSlope

    public init(_ query: FontQuery, slope: FontSlope = .upright) {
        self.query = query
        self.slope = slope
    }

    private enum Key: String, CodingKey { case query, slope }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        query = try c.decode(FontQuery.self, forKey: .query)
        slope = try c.decodeIfPresent(FontSlope.self, forKey: .slope) ?? .upright
    }
}

/// A sidecar next to a DTCG resolver document: typography token path → binding.
/// JSON: `{"version": 1, "status": "candidate", "bindings": {"font.body": {"query": {"selector": "sans.source"}}}}`.
public struct FontBindings: Hashable, Sendable, Codable {
    public var version: Int
    public var status: String
    public var bindings: [TokenPath: FontBinding]

    public init(version: Int = 1, status: String, bindings: [TokenPath: FontBinding]) {
        self.version = version
        self.status = status
        self.bindings = bindings
    }

    private enum Key: String, CodingKey { case version, status, bindings }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        version = try c.decode(Int.self, forKey: .version)
        guard version == 1 else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "unsupported version \(version)")
        }
        status = try c.decode(String.self, forKey: .status)
        let raw = try c.decode([String: FontBinding].self, forKey: .bindings)
        // Two spellings of one path (`a.b`, `a..b`) are refused: neither binding is picked.
        bindings = try Dictionary(raw.map { (TokenPath($0.key), $0.value) }, uniquingKeysWith: { _, _ in
            throw DecodingError.dataCorruptedError(forKey: .bindings, in: c, debugDescription: "two bindings for one token path")
        })
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(version, forKey: .version)
        try c.encode(status, forKey: .status)
        try c.encode(Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.description, $0.value) }), forKey: .bindings)
    }

    /// The candidate bindings of ``DTCGResolver/typographyCandidate()``: body and emphasis on
    /// `sans.source`, code on `mono.default`. Candidate only; not a production default.
    public static func candidate() throws -> FontBindings {
        try JSONDecoder().decode(FontBindings.self, from: Bundle.module.resourceData("ct-d01-font-bindings"))
    }
}

/// A typography role resolved to one exact face, with the token's own spacing
/// converted once to points. Line height stays a token value (Typography reports
/// raw metrics only).
public struct ResolvedTypography: Hashable, Sendable {
    public let role: TokenPath
    /// The DTCG composite as resolved, including its display `fontFamily` label.
    public let style: TypographyStyle
    public let binding: FontBinding
    /// The request handed to Typography: the token's CSS px size and weight, the binding's query and slope.
    public let request: FaceRequest
    public let face: ResolvedFace
    /// `style.fontSize` px × 0.75, computed by Typography (equals `face.sizePoints`).
    public var sizePoints: Double { face.sizePoints }
    /// `style.letterSpacing` px × 0.75.
    public var letterSpacingPoints: Double { style.letterSpacing * 0.75 }
    /// `style.lineHeight` × size in points.
    public var lineHeightPoints: Double { style.lineHeight * face.sizePoints }
}

public enum TypographyResolutionError: Error, Hashable, Sendable {
    /// No token at this path in the theme.
    case missingToken(TokenPath)
    /// The token is not a DTCG typography composite.
    case notTypography(TokenPath)
    /// The role has no font binding; its display label is never looked up as a font.
    case unboundRole(TokenPath)
    case invalidRequest(TokenPath, FaceRequestError)
    /// Typography refused the face; no other face is tried.
    case selection(TokenPath, FaceSelectionError)
}

extension Theme {
    /// Resolve the typography token at `role` through its binding and `resolver`.
    public func resolveTypography(_ role: TokenPath, bindings: FontBindings, resolver: FaceResolver)
        throws(TypographyResolutionError) -> ResolvedTypography {
        guard let value = self[role] else { throw .missingToken(role) }
        guard case .typography(let style) = value else { throw .notTypography(role) }
        guard let binding = bindings.bindings[role] else { throw .unboundRole(role) }
        let request: FaceRequest
        do {
            request = try FaceRequest(binding.query, weight: style.fontWeight, slope: binding.slope,
                                      size: style.fontSize, unit: .cssPixel)
        } catch { throw .invalidRequest(role, error) }
        let face: ResolvedFace
        do { face = try resolver.resolve(request) } catch { throw .selection(role, error) }
        return ResolvedTypography(role: role, style: style, binding: binding, request: request, face: face)
    }

    /// Resolve every bound typography role, sorted by path. Fails on the first error.
    public func resolveTypography(bindings: FontBindings, resolver: FaceResolver)
        throws(TypographyResolutionError) -> [ResolvedTypography] {
        var out: [ResolvedTypography] = []
        for role in bindings.bindings.keys.sorted(by: { $0.description < $1.description }) {
            out.append(try resolveTypography(role, bindings: bindings, resolver: resolver))
        }
        return out
    }

    /// Resolve exactly `roles`, in their order, for example `StyleBindings.typographyRoles`. Unlike
    /// ``resolveTypography(bindings:resolver:)`` a required role without a binding is an error
    /// (`unboundRole`), and bindings of other roles are ignored. Fails on the first error.
    public func resolveTypography(roles: [TokenPath], bindings: FontBindings, resolver: FaceResolver)
        throws(TypographyResolutionError) -> [ResolvedTypography] {
        var out: [ResolvedTypography] = []
        for role in roles {
            out.append(try resolveTypography(role, bindings: bindings, resolver: resolver))
        }
        return out
    }
}

extension DiagramProfile {
    /// The font bindings made for this profile's theme: one typed binding per typography role.
    /// Do not combine them with another theme, whose display names may name other families.
    public func fontBindings() throws -> FontBindings {
        try JSONDecoder().decode(FontBindings.self, from: Bundle.module.resourceData("\(rawValue)-font-bindings"))
    }
}
#endif
