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
    /// A font selector in ``StyleResourceBindings/fonts`` or ``StyleResourceBindings/families``.
    public var font: StyleField<String>
    /// A DTCG `color` token for the text.
    public var foreground: StyleField<TokenPath>
    /// A selector in ``StyleResourceBindings/paints`` or ``StyleResourceBindings/fills``.
    public var surface: StyleField<String>
    /// DTCG `dimension` tokens for the space around the block.
    public var spaceBefore: StyleField<TokenPath>
    public var spaceAfter: StyleField<TokenPath>
    /// DTCG `dimension` tokens for the space inside the box: above and below the content, and beside it.
    public var paddingBlock: StyleField<TokenPath>
    public var paddingInline: StyleField<TokenPath>
    /// A DTCG `border` token, or a selector in ``StyleResourceBindings/borders``, for every side that has none of its own.
    public var border: StyleField<TokenPath>
    /// DTCG `border` tokens for one side. They win over `border` from any style in the chain.
    public var borderTop: StyleField<TokenPath>
    public var borderEnd: StyleField<TokenPath>
    public var borderBottom: StyleField<TokenPath>
    public var borderStart: StyleField<TokenPath>
    /// A DTCG `dimension` token for the rounded corners.
    public var radius: StyleField<TokenPath>
    /// A DTCG `dimension` token for the font size alone. It wins over `typography` from any style in the chain, as
    /// `leading` and `weight` do.
    public var size: StyleField<TokenPath>
    /// A DTCG `number` token for the line height.
    public var leading: StyleField<TokenPath>
    /// A DTCG `dimension` token for the widest line.
    public var measure: StyleField<TokenPath>
    public var weight: StyleField<StyleFontWeight>
    public var slant: StyleField<StyleFontSlant>
    public var decoration: StyleField<StyleTextDecoration>
    public var alignment: StyleField<StyleAlignment>
    /// DTCG `dimension` tokens for indents and the space between the items of a list.
    public var firstLineIndent: StyleField<TokenPath>
    public var indent: StyleField<TokenPath>
    public var itemSpacing: StyleField<TokenPath>
    public var markerPosition: StyleField<StyleMarkerPosition>
    public var marker: StyleField<StyleMarkerKind>
    /// A selector in ``StyleResourceBindings/palettes``.
    public var palette: StyleField<String>

    public init(
        inherits: String? = nil, typography: StyleField<TokenPath> = .inherit, font: StyleField<String> = .inherit,
        foreground: StyleField<TokenPath> = .inherit, surface: StyleField<String> = .inherit,
        spaceBefore: StyleField<TokenPath> = .inherit, spaceAfter: StyleField<TokenPath> = .inherit,
        paddingBlock: StyleField<TokenPath> = .inherit, paddingInline: StyleField<TokenPath> = .inherit,
        border: StyleField<TokenPath> = .inherit, borderTop: StyleField<TokenPath> = .inherit,
        borderEnd: StyleField<TokenPath> = .inherit, borderBottom: StyleField<TokenPath> = .inherit,
        borderStart: StyleField<TokenPath> = .inherit, radius: StyleField<TokenPath> = .inherit,
        size: StyleField<TokenPath> = .inherit,
        leading: StyleField<TokenPath> = .inherit,
        measure: StyleField<TokenPath> = .inherit,
        weight: StyleField<StyleFontWeight> = .inherit,
        slant: StyleField<StyleFontSlant> = .inherit,
        decoration: StyleField<StyleTextDecoration> = .inherit,
        alignment: StyleField<StyleAlignment> = .inherit,
        firstLineIndent: StyleField<TokenPath> = .inherit,
        indent: StyleField<TokenPath> = .inherit,
        itemSpacing: StyleField<TokenPath> = .inherit,
        markerPosition: StyleField<StyleMarkerPosition> = .inherit,
        marker: StyleField<StyleMarkerKind> = .inherit,
        palette: StyleField<String> = .inherit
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
        self.size = size
        self.leading = leading
        self.measure = measure
        self.weight = weight
        self.slant = slant
        self.decoration = decoration
        self.alignment = alignment
        self.firstLineIndent = firstLineIndent
        self.indent = indent
        self.itemSpacing = itemSpacing
        self.markerPosition = markerPosition
        self.marker = marker
        self.palette = palette
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case inherits, typography, font, foreground, surface, spaceBefore, spaceAfter
        case paddingBlock, paddingInline, border, borderTop, borderEnd, borderBottom, borderStart, radius
        case size, leading, measure, weight, slant, decoration, alignment, firstLineIndent, indent, itemSpacing
        case markerPosition, marker, palette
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
        size = try c.decodeField(TokenPath.self, forKey: .size)
        leading = try c.decodeField(TokenPath.self, forKey: .leading)
        measure = try c.decodeField(TokenPath.self, forKey: .measure)
        weight = try c.decodeField(StyleFontWeight.self, forKey: .weight)
        slant = try c.decodeField(StyleFontSlant.self, forKey: .slant)
        decoration = try c.decodeField(StyleTextDecoration.self, forKey: .decoration)
        alignment = try c.decodeField(StyleAlignment.self, forKey: .alignment)
        firstLineIndent = try c.decodeField(TokenPath.self, forKey: .firstLineIndent)
        indent = try c.decodeField(TokenPath.self, forKey: .indent)
        itemSpacing = try c.decodeField(TokenPath.self, forKey: .itemSpacing)
        markerPosition = try c.decodeField(StyleMarkerPosition.self, forKey: .markerPosition)
        marker = try c.decodeField(StyleMarkerKind.self, forKey: .marker)
        palette = try c.decodeField(String.self, forKey: .palette)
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
        try c.encodeField(size, forKey: .size)
        try c.encodeField(leading, forKey: .leading)
        try c.encodeField(measure, forKey: .measure)
        try c.encodeField(weight, forKey: .weight)
        try c.encodeField(slant, forKey: .slant)
        try c.encodeField(decoration, forKey: .decoration)
        try c.encodeField(alignment, forKey: .alignment)
        try c.encodeField(firstLineIndent, forKey: .firstLineIndent)
        try c.encodeField(indent, forKey: .indent)
        try c.encodeField(itemSpacing, forKey: .itemSpacing)
        try c.encodeField(markerPosition, forKey: .markerPosition)
        try c.encodeField(marker, forKey: .marker)
        try c.encodeField(palette, forKey: .palette)
    }
}

/// Reusable styles, their assignment to document roles and the target settings.
public struct StyleSheetDocument: Codable, Equatable, Sendable {
    public static let format = "swift-styles.stylesheet/1"
    /// The format of a style sheet that uses what came with ``StyleDocument``: single text and list properties, the
    /// named fonts, fills, borders and palettes, and a ``Library``. Earlier releases refuse it instead of dropping them.
    public static let extendedFormat = "swift-styles.stylesheet/2"

    public struct Paper: Codable, Equatable, Sendable {
        public var background: TokenPath
    }

    /// Settings applied once at each target's boundary.
    public struct Targets: Codable, Equatable, Sendable {
        public struct CSS: Codable, Equatable, Sendable {
            /// CSS pixels per rem. The document profile uses 16.
            public var pxPerRem: Double
            /// `"source"` keeps the unit of each `dimension` token. Absent, every length is written in rem.
            public var units: String?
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

    /// Resources that the theme holds even if no style uses them, by token path or selector. Targets read some by
    /// their name, such as `color/accent`, `color/rule`, `scale/leading` and `palette/categorical`. With a library the
    /// labels of the theme's colors and scale steps are the tokens' descriptions.
    public struct Library: Codable, Equatable, Sendable {
        public var colors: [TokenPath]
        public var sizes: [TokenPath]
        public var spacings: [TokenPath]
        public var leadings: [TokenPath]
        public var measures: [TokenPath]
        public var fonts: [String]
        public var surfaces: [String]
        public var palettes: [String]

        public init(
            colors: [TokenPath] = [], sizes: [TokenPath] = [], spacings: [TokenPath] = [], leadings: [TokenPath] = [],
            measures: [TokenPath] = [], fonts: [String] = [], surfaces: [String] = [], palettes: [String] = []
        ) {
            self.colors = colors
            self.sizes = sizes
            self.spacings = spacings
            self.leadings = leadings
            self.measures = measures
            self.fonts = fonts
            self.surfaces = surfaces
            self.palettes = palettes
        }

        private enum CodingKeys: String, CodingKey {
            case colors, sizes, spacings, leadings, measures, fonts, surfaces, palettes
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func paths(_ key: CodingKeys) throws -> [TokenPath] { try c.decodeIfPresent([TokenPath].self, forKey: key) ?? [] }
            func names(_ key: CodingKeys) throws -> [String] { try c.decodeIfPresent([String].self, forKey: key) ?? [] }
            self.init(
                colors: try paths(.colors), sizes: try paths(.sizes), spacings: try paths(.spacings),
                leadings: try paths(.leadings), measures: try paths(.measures), fonts: try names(.fonts),
                surfaces: try names(.surfaces), palettes: try names(.palettes))
        }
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
    public var library: Library?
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

/// A font by the name of its family. No file is bound, so a target uses the installed family or `generic`.
public struct FontFamilyBinding: Codable, Equatable, Sendable {
    /// A DTCG `fontFamily` token.
    public var token: TokenPath?
    /// The name itself, for one that the token type doesn't allow.
    public var family: String?
    public var generic: GenericFontFamily
    public var label: String?

    public init(token: TokenPath, generic: GenericFontFamily, label: String? = nil) {
        self.token = token
        self.generic = generic
        self.label = label
    }

    public init(family: String, generic: GenericFontFamily, label: String? = nil) {
        self.family = family
        self.generic = generic
        self.label = label
    }
}

/// A background: a DTCG `color` token, or a gradient to a second one.
public struct FillBinding: Codable, Equatable, Sendable {
    public var color: TokenPath
    public var secondary: TokenPath?
    public var label: String?

    public init(color: TokenPath, secondary: TokenPath? = nil, label: String? = nil) {
        self.color = color
        self.secondary = secondary
        self.label = label
    }
}

/// A line from a DTCG `dimension` and a `color` token of its own. A width of zero is no line.
public struct BorderBinding: Codable, Hashable, Sendable {
    public var width: TokenPath
    public var color: TokenPath
    public var style: StyleBorderStyle

    public init(width: TokenPath, color: TokenPath, style: StyleBorderStyle) {
        self.width = width
        self.color = color
        self.style = style
    }
}

/// The colors of data series, as DTCG `color` tokens in order.
public struct PaletteBinding: Codable, Equatable, Sendable {
    public var colors: [TokenPath]
    public var label: String?

    public init(colors: [TokenPath], label: String? = nil) {
        self.colors = colors
        self.label = label
    }
}

/// Concrete resources a style project uses.
public struct StyleResourceBindings: Codable, Equatable, Sendable {
    public static let format = "swift-styles.resources/1"
    public var format: String
    public var fonts: [String: FontResourceBinding]
    public var paints: [String: PaintBinding]
    public var families: [String: FontFamilyBinding]
    public var fills: [String: FillBinding]
    public var borders: [String: BorderBinding]
    public var palettes: [String: PaletteBinding]

    public init(
        format: String = Self.format, fonts: [String: FontResourceBinding] = [:], paints: [String: PaintBinding] = [:],
        families: [String: FontFamilyBinding] = [:], fills: [String: FillBinding] = [:],
        borders: [String: BorderBinding] = [:], palettes: [String: PaletteBinding] = [:]
    ) {
        self.format = format
        self.fonts = fonts
        self.paints = paints
        self.families = families
        self.fills = fills
        self.borders = borders
        self.palettes = palettes
    }

    private enum CodingKeys: String, CodingKey { case format, fonts, paints, families, fills, borders, palettes }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            format: try c.decode(String.self, forKey: .format),
            fonts: try c.decode([String: FontResourceBinding].self, forKey: .fonts),
            paints: try c.decode([String: PaintBinding].self, forKey: .paints),
            families: try c.decodeIfPresent([String: FontFamilyBinding].self, forKey: .families) ?? [:],
            fills: try c.decodeIfPresent([String: FillBinding].self, forKey: .fills) ?? [:],
            borders: try c.decodeIfPresent([String: BorderBinding].self, forKey: .borders) ?? [:],
            palettes: try c.decodeIfPresent([String: PaletteBinding].self, forKey: .palettes) ?? [:])
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(format, forKey: .format)
        try c.encode(fonts, forKey: .fonts)
        try c.encode(paints, forKey: .paints)
        if !families.isEmpty { try c.encode(families, forKey: .families) }
        if !fills.isEmpty { try c.encode(fills, forKey: .fills) }
        if !borders.isEmpty { try c.encode(borders, forKey: .borders) }
        if !palettes.isEmpty { try c.encode(palettes, forKey: .palettes) }
    }
}
