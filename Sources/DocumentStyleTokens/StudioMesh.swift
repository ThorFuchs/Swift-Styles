// SPDX-License-Identifier: Apache-2.0
// A 3×3 mesh gradient as an editor changes it. A theme has no field for a mesh, so an app keeps this
// value itself. Presets and generated meshes come from Swift-Color.
import ColorKit
import Foundation
import Paint

/// Nine points in the unit box, row by row, y down. The corners are fixed, a point on an edge moves
/// along its edge, and the center moves freely as long as no cell folds.
public struct StudioMesh: Codable, Hashable, Sendable {
    public struct Point: Codable, Hashable, Sendable {
        public var x: Double
        public var y: Double
        /// `#RRGGBB`.
        public var color: String

        public init(x: Double, y: Double, color: String) {
            self.x = x
            self.y = y
            self.color = color
        }
    }

    public enum Invalid: Error, Equatable, Sendable {
        case pointCount(Int)
        case color(String)
        /// A point left the box, its edge or its corner.
        case outside(Int)
        /// Two points are too close, or a cell folds.
        case folded
    }

    /// The least distance between neighbors in a row or column.
    public static let minimumGap = 0.08
    /// Point names in order, for labels.
    public static let names = ["Top Left", "Top Edge", "Top Right", "Left Edge", "Center", "Right Edge",
                               "Bottom Left", "Bottom Edge", "Bottom Right"]

    public var points: [Point]
    /// Behind and around the mesh, `#RRGGBB`.
    public var background: String
    /// Smooth color transitions across the cells.
    public var smoothsColors: Bool

    public init(points: [Point], background: String, smoothsColors: Bool = true) {
        self.points = points
        self.background = background
        self.smoothsColors = smoothsColors
    }

    /// An even grid. Nine colors go to the points in order; fewer repeat.
    public init?(colors: [String], background: String? = nil) {
        guard let first = colors.first else { return nil }
        self.init(points: (0..<9).map { index in
            let place = Self.grid(index)
            return Point(x: place.x, y: place.y, color: colors[index % colors.count])
        }, background: background ?? first)
    }

    /// A start from a gradient, along the diagonal. It is not the same picture as the gradient.
    public init?(_ gradient: StudioGradient) {
        let colors = (0..<9).compactMap { gradient.color(at: Double($0 / 3 + $0 % 3) / 4) }
        guard colors.count == 9 else { return nil }
        self.init(colors: colors)
    }

    /// A mesh of Swift-Color with concrete colors.
    public init(_ mesh: ResolvedMesh) throws {
        func hex(_ value: ColorValue) throws -> String { StudioColor.hex(try value.rgbColor(mapping: .reduceChroma).channels) }
        self.init(points: try zip(mesh.points, mesh.colors).map { Point(x: $0.x, y: $0.y, color: try hex($1)) },
                  background: try hex(mesh.background), smoothsColors: mesh.smoothsColors)
        self = try validated()
    }

    /// The bundled preset on a page of this color.
    public init(preset: MeshPreset, page: String, catalog: ColorCatalog) throws {
        guard let page = RGBColor(hex: page) else { throw Invalid.color(page) }
        try self.init(preset.resolved(in: catalog, background: ColorValue(page)))
    }

    /// A generated mesh with the colors of a bundled palette. The same seed gives the same mesh.
    public init(seed: UInt32, palette: ColorPalette, page: String, presets: PaintPresets, catalog: ColorCatalog) throws {
        let mesh = try presets.seededMesh(seed: seed, palette: palette.members, catalog: catalog)
        try self.init(preset: mesh, page: page, catalog: catalog)
    }

    static func grid(_ index: Int) -> (x: Double, y: Double) { (Double(index % 3) / 2, Double(index / 3) / 2) }

    /// Whether the point can move along x or y.
    public static func moves(_ index: Int) -> (x: Bool, y: Bool) { (index % 3 == 1, index / 3 == 1) }

    /// The mesh with uppercase colors, or why it isn't valid. Nothing is repaired.
    public func validated() throws(Invalid) -> StudioMesh {
        guard points.count == 9 else { throw .pointCount(points.count) }
        func color(_ hex: String) throws(Invalid) -> String {
            guard let rgb = StudioColor.components(hex) else { throw .color(hex) }
            return StudioColor.hex(rgb)
        }
        var result = self
        result.background = try color(background)
        for (index, point) in points.enumerated() {
            result.points[index].color = try color(point.color)
            let home = Self.grid(index), moves = Self.moves(index)
            guard (0...1).contains(point.x), (0...1).contains(point.y),
                  moves.x || point.x == home.x, moves.y || point.y == home.y else { throw .outside(index) }
        }
        for index in 0..<9 {
            if index % 3 < 2, points[index + 1].x - points[index].x < Self.minimumGap { throw .folded }
            if index < 6, points[index + 3].y - points[index].y < Self.minimumGap { throw .folded }
        }
        // Every cell stays convex and keeps its orientation.
        for cell in [0, 1, 3, 4] {
            let corners = [points[cell], points[cell + 1], points[cell + 4], points[cell + 3]]
            for index in 0..<4 {
                let a = corners[index], b = corners[(index + 1) % 4], c = corners[(index + 2) % 4]
                guard (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0.0005 else { throw .folded }
            }
        }
        return result
    }

    /// Moves a point as far as its corner or edge permits. A move that folds the mesh is refused and
    /// returns `false`.
    @discardableResult
    public mutating func movePoint(_ index: Int, x: Double, y: Double) -> Bool {
        guard points.indices.contains(index), x.isFinite, y.isFinite else { return false }
        let moves = Self.moves(index)
        guard moves.x || moves.y else { return false }
        var moved = self
        if moves.x { moved.points[index].x = min(1, max(0, x)) }
        if moves.y { moved.points[index].y = min(1, max(0, y)) }
        guard (try? moved.validated()) != nil else { return false }
        self = moved
        return true
    }

    /// Puts every point back on the even grid. Colors stay.
    public mutating func resetPositions() {
        for index in points.indices where index < 9 { (points[index].x, points[index].y) = Self.grid(index) }
    }
}
