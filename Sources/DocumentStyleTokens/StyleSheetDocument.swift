// SPDX-License-Identifier: Apache-2.0
// The editable parts of a document style project, each in its own file:
//
//   a) DTCG source and modes   → a DTCG 2025.10 resolver document (DesignTokensCore)
//   b) concrete resources       → `StyleResourceBindings` (fonts by digest, tiles by catalog ID)
//   c) reusable styles          → `StyleSheetDocument.styles`
//   d) role assignments, targets → `StyleSheetDocument.assignments` and `.targets`
//
// None of these files uses a proprietary DTCG type. Token paths stay dotted DTCG paths; theme
// resource IDs are named explicitly in `resourceNames`, never derived by replacing dots.
import DesignTokensCore
import DocumentStyles
import Foundation

/// A style property that is inherited when absent, removed by an explicit JSON `null`, and set
/// by any other value. A zero length is a value, not a removal.
public enum StyleField<Value: Codable & Equatable & Sendable>: Equatable, Sendable {
    case inherit
    case remove
    case value(Value)

    /// The value, if set.
    public var wrapped: Value? {
        if case .value(let value) = self { return value }
        return nil
    }
}

extension KeyedDecodingContainer {
    func decodeField<Value>(_ type: Value.Type, forKey key: Key) throws -> StyleField<Value> {
        guard contains(key) else { return .inherit }
        if try decodeNil(forKey: key) { return .remove }
        return .value(try decode(Value.self, forKey: key))
    }
}

extension KeyedEncodingContainer {
    mutating func encodeField<Value>(_ field: StyleField<Value>, forKey key: Key) throws {
        switch field {
        case .inherit: break
        case .remove: try encodeNil(forKey: key)
        case .value(let value): try encode(value, forKey: key)
        }
    }
}

/// A reusable style. It names token paths and resource selectors, never literal values.
public struct StyleDefinition: Codable, Equatable, Sendable {
    /// The style this one inherits from.
    public var inherits: String?
    /// A DTCG `typography` token: size, line height and weight.
    public var typography: StyleField<TokenPath>
    /// A font selector in ``StyleResourceBindings/fonts``.
    public var font: StyleField<String>
    /// A DTCG `color` token for the text.
    public var foreground: StyleField<TokenPath>
    /// A paint binding in ``StyleResourceBindings/paints``.
    public var surface: StyleField<String>
    /// DTCG `dimension` tokens for the space around the block.
    public var spaceBefore: StyleField<TokenPath>
    public var spaceAfter: StyleField<TokenPath>
    /// DTCG `dimension` tokens for the space inside the box: above and below the content, and beside it.
    public var paddingBlock: StyleField<TokenPath>
    public var paddingInline: StyleField<TokenPath>
    /// A DTCG `border` token for every side that has none of its own.
    public var border: StyleField<TokenPath>
    /// DTCG `border` tokens for one side. They win over `border` from any style in the chain.
    public var borderTop: StyleField<TokenPath>
    public var borderEnd: StyleField<TokenPath>
    public var borderBottom: StyleField<TokenPath>
    public var borderStart: StyleField<TokenPath>
    /// A DTCG `dimension` token for the rounded corners.
    public var radius: StyleField<TokenPath>

    public init(
        inherits: String? = nil, typography: StyleField<TokenPath> = .inherit, font: StyleField<String> = .inherit,
        foreground: StyleField<TokenPath> = .inherit, surface: StyleField<String> = .inherit,
        spaceBefore: StyleField<TokenPath> = .inherit, spaceAfter: StyleField<TokenPath> = .inherit,
        paddingBlock: StyleField<TokenPath> = .inherit, paddingInline: StyleField<TokenPath> = .inherit,
        border: StyleField<TokenPath> = .inherit, borderTop: StyleField<TokenPath> = .inherit,
        borderEnd: StyleField<TokenPath> = .inherit, borderBottom: StyleField<TokenPath> = .inherit,
        borderStart: StyleField<TokenPath> = .inherit, radius: StyleField<TokenPath> = .inherit
    ) {
        self.inherits = inherits
        self.typography = typography
        self.font = font
        self.foreground = foreground
        self.surface = surface
        self.spaceBefore = spaceBefore
        self.spaceAfter = spaceAfter
        self.paddingBlock = paddingBlock
        self.paddingInline = paddingInline
        self.border = border
        self.borderTop = borderTop
        self.borderEnd = borderEnd
        self.borderBottom = borderBottom
        self.borderStart = borderStart
        self.radius = radius
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case inherits, typography, font, foreground, surface, spaceBefore, spaceAfter
        case paddingBlock, paddingInline, border, borderTop, borderEnd, borderBottom, borderStart, radius
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inherits = try c.decodeIfPresent(String.self, forKey: .inherits)
        typography = try c.decodeField(TokenPath.self, forKey: .typography)
        font = try c.decodeField(String.self, forKey: .font)
        foreground = try c.decodeField(TokenPath.self, forKey: .foreground)
        surface = try c.decodeField(String.self, forKey: .surface)
        spaceBefore = try c.decodeField(TokenPath.self, forKey: .spaceBefore)
        spaceAfter = try c.decodeField(TokenPath.self, forKey: .spaceAfter)
        paddingBlock = try c.decodeField(TokenPath.self, forKey: .paddingBlock)
        paddingInline = try c.decodeField(TokenPath.self, forKey: .paddingInline)
        border = try c.decodeField(TokenPath.self, forKey: .border)
        borderTop = try c.decodeField(TokenPath.self, forKey: .borderTop)
        borderEnd = try c.decodeField(TokenPath.self, forKey: .borderEnd)
        borderBottom = try c.decodeField(TokenPath.self, forKey: .borderBottom)
        borderStart = try c.decodeField(TokenPath.self, forKey: .borderStart)
        radius = try c.decodeField(TokenPath.self, forKey: .radius)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(inherits, forKey: .inherits)
        try c.encodeField(typography, forKey: .typography)
        try c.encodeField(font, forKey: .font)
        try c.encodeField(foreground, forKey: .foreground)
        try c.encodeField(surface, forKey: .surface)
        try c.encodeField(spaceBefore, forKey: .spaceBefore)
        try c.encodeField(spaceAfter, forKey: .spaceAfter)
        try c.encodeField(paddingBlock, forKey: .paddingBlock)
        try c.encodeField(paddingInline, forKey: .paddingInline)
        try c.encodeField(border, forKey: .border)
        try c.encodeField(borderTop, forKey: .borderTop)
        try c.encodeField(borderEnd, forKey: .borderEnd)
        try c.encodeField(borderBottom, forKey: .borderBottom)
        try c.encodeField(borderStart, forKey: .borderStart)
        try c.encodeField(radius, forKey: .radius)
    }
}

/// Reusable styles, their assignment to document roles and the target settings.
public struct StyleSheetDocument: Codable, Equatable, Sendable {
    public static let format = "swift-styles.stylesheet/1"

    public struct Paper: Codable, Equatable, Sendable {
        public var background: TokenPath
    }

    /// Settings applied once at each target's boundary.
    public struct Targets: Codable, Equatable, Sendable {
        public struct CSS: Codable, Equatable, Sendable {
            /// CSS pixels per rem. The document profile uses 16.
            public var pxPerRem: Double
        }
        public struct Typst: Codable, Equatable, Sendable {
            /// Typographic points per CSS pixel. 16 px is 12 pt.
            public var ptPerPx: Double
        }
        public var css: CSS
        public var typst: Typst
        /// `"allowed"` lets a target without tile support draw a paint binding's `fallback` color, with a
        /// diagnostic. Absent or anything else forbids it, and strict export stops.
        public var paintFallback: String?
    }

    public var format: String
    public var name: String
    public var profile: String
    /// Theme resource names by token path or resource selector, such as `color.ink` → `ink`.
    public var resourceNames: [String: String]
    public var styles: [String: StyleDefinition]
    public var paper: Paper
    /// Style name by role ID, such as `body` → `reading`.
    public var assignments: [String: String]
    public var targets: Targets
}

/// A font face bound by provider revision, face ID, index and file digest.
public struct FontResourceBinding: Codable, Equatable, Sendable {
    public var provider: String
    public var revision: String
    public var catalogRevision: String?
    public var familyID: String
    public var familyName: String
    public var faceID: String
    public var faceIndex: Int
    /// The file's path in the provider at `revision`.
    public var file: String
    public var sha256: String
    public var weight: Int
    public var style: String
    public var generic: GenericFontFamily
    public var license: String
    /// Other bound faces of the same family, by selector, such as the bold cut. They are named
    /// explicitly: two bindings never form a family just because their names agree.
    public var alternates: [String]?
    /// The provider's opt-in runtime pack that ships the file, such as `sans`; `nil` for the base bundle.
    public var pack: String?

    public init(provider: String, revision: String, catalogRevision: String?, familyID: String, familyName: String,
                faceID: String, faceIndex: Int, file: String, sha256: String, weight: Int, style: String,
                generic: GenericFontFamily, license: String, alternates: [String]? = nil, pack: String? = nil) {
        self.provider = provider
        self.revision = revision
        self.catalogRevision = catalogRevision
        self.familyID = familyID
        self.familyName = familyName
        self.faceID = faceID
        self.faceIndex = faceIndex
        self.file = file
        self.sha256 = sha256
        self.weight = weight
        self.style = style
        self.generic = generic
        self.license = license
        self.alternates = alternates
        self.pack = pack
    }
}

/// A tile from Swift-Color's `TileCatalog`, with token-bound channels and cell.
public struct PaintBinding: Codable, Equatable, Sendable {
    public var kind: String
    public var catalog: String
    public var catalogVersion: String
    /// ``TileCatalogDigest`` of the catalog the binding was made with: the geometry identity.
    public var catalogDigest: String
    /// SHA-256 of the exact catalog file bytes (`tile-catalog.rhoe-v2.json`): the provenance identity.
    /// A strict export needs it to match the file the program ships.
    public var catalogSHA256: String?
    public var pattern: String
    public var key: String
    /// A DTCG `dimension` token for the cell width, and the height when `cellHeight` is absent.
    public var cell: TokenPath
    /// A DTCG `dimension` token for the height of a rectangular cell.
    public var cellHeight: TokenPath?
    /// Channel name (`background`, `primary`, …) → DTCG `color` token.
    public var channels: [String: TokenPath]
    /// Clockwise degrees in y-down space. CSS draws it; Typst tilings are axis-aligned, so a rotated
    /// tile there takes the fallback path.
    public var rotation: Double?
    /// Pattern origin in CSS pixels, relative to the filled box. Paint convention: the phase adds to it
    /// along the page axes, before the rotation. Use ``TilePlacement/fromRhoe(anchorX:anchorY:phaseX:phaseY:cellWidth:cellHeight:rotation:)``
    /// for offsets from Rhoe or GraphicsDesign.
    public var anchorX: Double?
    public var anchorY: Double?
    /// Phase in cell fractions, Paint convention.
    public var phaseX: Double?
    public var phaseY: Double?
    /// An opaque DTCG `color` token a target may draw instead of the tile, if the profile allows it.
    public var fallback: TokenPath?
    /// `true` when no substitute is acceptable: a target that cannot draw the tile refuses strict export.
    public var required: Bool?
}

/// Concrete resources a style project uses.
public struct StyleResourceBindings: Codable, Equatable, Sendable {
    public static let format = "swift-styles.resources/1"
    public var format: String
    public var fonts: [String: FontResourceBinding]
    public var paints: [String: PaintBinding]
}
