// SPDX-License-Identifier: Apache-2.0
// Colors for a palette: from one base color by harmony, or from Swift-Color's bundled palettes. The
// color computation is Swift-Color's `ColorGeneration`; this file only picks the steps and turns the
// results into the opaque sRGB values that a theme holds.
import ColorKit
import DocumentStyles
import Foundation

/// One color of a palette with a value for each mode.
public struct StudioSwatch: Codable, Hashable, Sendable {
    /// What the color is for. May be empty.
    public var name: String
    /// `#RRGGBB`.
    public var light: String
    /// `#RRGGBB`.
    public var dark: String

    public init(name: String = "", light: String, dark: String) {
        self.name = name
        self.light = light
        self.dark = dark
    }

    public subscript(mode: ThemeMode) -> String {
        get { mode == .light ? light : dark }
        set { if mode == .light { light = newValue } else { dark = newValue } }
    }

    /// The swatch with both colors as uppercase `#RRGGBB`.
    public func normalized() throws(StudioEditError) -> StudioSwatch {
        guard let l = StudioColor.components(light) else { throw .invalidHex(light) }
        guard let d = StudioColor.components(dark) else { throw .invalidHex(dark) }
        return StudioSwatch(name: name, light: StudioColor.hex(l), dark: StudioColor.hex(d))
    }
}

/// How the hues of a generated palette relate to the base color.
public enum ColorHarmony: String, CaseIterable, Codable, Identifiable, Sendable {
    case monochromatic, analogous, complementary, splitComplementary, triadic, square

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .monochromatic: "Monochromatic"
        case .analogous: "Analogous"
        case .complementary: "Complementary"
        case .splitComplementary: "Split Complementary"
        case .triadic: "Triadic"
        case .square: "Square"
        }
    }

    /// The number of colors a theme palette may have.
    public static let counts = 2...16

    /// The base color and its partners, the base first. A gray has no hue, so only
    /// `monochromatic` accepts one.
    public func partners(of base: ColorKit.Color) throws(ColorGenerationError) -> [ColorKit.Color] {
        switch self {
        case .monochromatic: [base]
        case .analogous: try ColorGeneration.offsets(base, [0, -30, 30])
        case .complementary: try ColorGeneration.complementary(base)
        case .splitComplementary: try ColorGeneration.splitComplementary(base)
        case .triadic: try ColorGeneration.triadic(base)
        case .square: try ColorGeneration.square(base)
        }
    }

    /// `count` colors from `base`, which is the first one. When the harmony has fewer hues, the next
    /// rounds repeat them lighter and darker in turn. The same input always gives the same colors.
    ///
    /// The dark value of a color keeps its hue and moves its OKLab lightness into the upper half, so
    /// the order from dark to light stays. Neither value is a promise of contrast:
    /// ``PaletteFinding`` checks the result against the page.
    public func swatches(base hex: String, count: Int) throws -> [StudioSwatch] {
        guard Self.counts.contains(count) else { throw ColorGenerationError.invalidCount(count) }
        guard let rgb = StudioColor.components(hex) else { throw StudioEditError.invalidHex(hex) }
        let partners = try partners(of: .srgb(rgb[0], rgb[1], rgb[2]))
        let rounds = (count + partners.count - 1) / partners.count
        let lighter = rounds / 2, darker = (rounds - 1) / 2
        return try (0..<count).map { index in
            let round = index / partners.count, partner = partners[index % partners.count]
            let color = if round == 0 {
                partner
            } else if round % 2 == 1 {
                try ColorGeneration.tint(partner, amount: 0.65 * Double((round + 1) / 2) / Double(lighter))
            } else {
                try ColorGeneration.shade(partner, amount: 0.5 * Double(round / 2) / Double(darker))
            }
            return StudioSwatch(light: Self.hex(color), dark: Self.hex(try Self.onDark(color)))
        }
    }

    private static func onDark(_ color: ColorKit.Color) throws(ColorGenerationError) -> ColorKit.Color {
        let lightness = min(1, max(0, color.components(in: .oklab)[0]))
        let target = 0.5 + 0.45 * lightness
        return target >= lightness
            ? try ColorGeneration.tint(color, amount: lightness == 1 ? 0 : (target - lightness) / (1 - lightness))
            : try ColorGeneration.shade(color, amount: 1 - target / lightness)
    }

    private static func hex(_ color: ColorKit.Color) -> String {
        StudioColor.hex(color.mapped(into: .srgb, using: .reduceChroma).components(in: .srgb))
    }
}

extension ColorPalette {
    /// `Categorical · Editorial` for `categorical.editorial`.
    public var title: String {
        id.split(separator: ".").map { $0.split(separator: "-").map(\.capitalized).joined(separator: " ") }.joined(separator: " · ")
    }

    /// The colors as swatches. The catalog has one value per color, so both modes start with it.
    public func swatches(in catalog: ColorCatalog) throws -> [StudioSwatch] {
        try zip(memberPaths(), values(in: catalog)).map { path, value in
            let hex = StudioColor.hex(try value.rgbColor(mapping: .reduceChroma).channels)
            return StudioSwatch(name: path.split(separator: ".").dropFirst(2).joined(separator: " ").capitalized,
                                light: hex, dark: hex)
        }
    }
}

extension RGBColor {
    var channels: [Double] { [red, green, blue] }
}

/// What makes a palette hard to read. A finding is advice; it does not stop an apply.
public enum PaletteFinding: Hashable, Sendable {
    /// Less than 3:1 against the page, which marks in a chart need (WCAG 2.2, 1.4.11).
    case lowContrast(index: Int, mode: ThemeMode, ratio: Double)
    /// The color is the same as an earlier one.
    case repeated(index: Int, of: Int, mode: ThemeMode)

    public static let minimumContrast = 3.0

    public var mode: ThemeMode {
        switch self {
        case .lowContrast(_, let mode, _), .repeated(_, _, let mode): mode
        }
    }

    /// The findings of a palette on a page with these colors. A color that isn't valid has none.
    public static func check(_ swatches: [StudioSwatch], page: StudioSwatch) -> [PaletteFinding] {
        ThemeMode.allCases.flatMap { mode -> [PaletteFinding] in
            let colors = swatches.map { StudioColor.components($0[mode]).map(StudioColor.hex) }
            return colors.enumerated().flatMap { index, color -> [PaletteFinding] in
                guard let color else { return [] }
                var found: [PaletteFinding] = []
                if let ratio = StudioColor.contrast(color, page[mode]), ratio < minimumContrast {
                    found.append(.lowContrast(index: index, mode: mode, ratio: ratio))
                }
                if let first = colors.firstIndex(of: color), first < index {
                    found.append(.repeated(index: index, of: first, mode: mode))
                }
                return found
            }
        }
    }
}
