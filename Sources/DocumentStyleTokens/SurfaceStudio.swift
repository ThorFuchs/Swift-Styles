// SPDX-License-Identifier: Apache-2.0
// Surface Studio's model: the bundled tile catalog by family, one paint binding with the state of
// each channel, and its placement. A view shows this; edits go through `StyleProjectDraft`, so they
// are undoable and saved like any other edit. Paint draws the resolved values.
import DesignTokensCore
import Foundation
import Paint

/// Where a tile lattice sits: origin, phase and rotation in Paint's convention. Paint adds the phase
/// along the page axes and then rotates the cell around the shifted origin.
public struct TilePlacement: Equatable, Sendable {
    /// Pattern origin in CSS pixels, relative to the filled box.
    public var anchorX: Double
    public var anchorY: Double
    /// Phase in cell fractions.
    public var phaseX: Double
    public var phaseY: Double
    /// Clockwise degrees in y-down space.
    public var rotation: Double

    public init(anchorX: Double = 0, anchorY: Double = 0, phaseX: Double = 0, phaseY: Double = 0, rotation: Double = 0) {
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.phaseX = phaseX
        self.phaseY = phaseY
        self.rotation = rotation
    }

    public enum Invalid: Error, Equatable, Sendable {
        case notFinite(String)
        case invalidCell
        /// The basis shears the cell: Paint draws only rotated rectangles. An affine target would be needed.
        case shear(degrees: Double)
        /// The basis mirrors the cell.
        case mirrored
    }

    /// Converts an offset from Rhoe or GraphicsDesign. Both read the tile at `B⁻¹(x − A) + φ` with
    /// `B = R(θ)·diag(w, h)`, so their phase moves along the rotated cell axes. Paint moves it along
    /// the page axes, so the phase becomes part of the origin: `T = A − B·(frac φx, frac φy)` and
    /// phase zero. Width, height and anchor must be in the same unit; `rotation` is in degrees.
    /// Existing Paint data is read as it is and never goes through this conversion.
    public static func fromRhoe(
        anchorX: Double, anchorY: Double, phaseX: Double, phaseY: Double,
        cellWidth: Double, cellHeight: Double, rotation: Double
    ) throws(Invalid) -> TilePlacement {
        let values = ["anchorX": anchorX, "anchorY": anchorY, "phaseX": phaseX, "phaseY": phaseY,
                      "cellWidth": cellWidth, "cellHeight": cellHeight, "rotation": rotation]
        for (name, value) in values.sorted(by: { $0.key < $1.key }) where !value.isFinite { throw .notFinite(name) }
        guard cellWidth > 0, cellHeight > 0 else { throw .invalidCell }
        let u = phaseX - phaseX.rounded(.down), v = phaseY - phaseY.rounded(.down)
        let theta = rotation * .pi / 180
        let c = cos(theta), s = sin(theta)
        return TilePlacement(
            anchorX: anchorX - c * cellWidth * u + s * cellHeight * v,
            anchorY: anchorY - s * cellWidth * u - c * cellHeight * v,
            phaseX: 0, phaseY: 0, rotation: rotation)
    }
}

extension TilePlacement {
    /// Converts a Rhoe or GraphicsDesign offset given with its full cell basis `B = (b1 | b2)`, the two
    /// cell edges as columns. A rotated rectangle becomes cell size, rotation and Paint origin; a
    /// sheared or mirrored basis is refused instead of being approximated.
    public static func fromRhoe(
        anchorX: Double, anchorY: Double, phaseX: Double, phaseY: Double,
        basis b1: (x: Double, y: Double), _ b2: (x: Double, y: Double)
    ) throws(Invalid) -> (placement: TilePlacement, cellWidth: Double, cellHeight: Double) {
        for (name, value) in [("b1.x", b1.x), ("b1.y", b1.y), ("b2.x", b2.x), ("b2.y", b2.y)] where !value.isFinite {
            throw .notFinite(name)
        }
        let w = (b1.x * b1.x + b1.y * b1.y).squareRoot(), h = (b2.x * b2.x + b2.y * b2.y).squareRoot()
        guard w > 0, h > 0 else { throw .invalidCell }
        let determinant = b1.x * b2.y - b1.y * b2.x
        guard determinant > 0 else { throw determinant == 0 ? .invalidCell : .mirrored }
        let cosine = (b1.x * b2.x + b1.y * b2.y) / (w * h)
        let shear = 90 - acos(max(-1, min(1, cosine))) * 180 / .pi
        guard abs(shear) < 1e-9 else { throw .shear(degrees: shear) }
        let rotation = atan2(b1.y, b1.x) * 180 / .pi
        let placement = try fromRhoe(anchorX: anchorX, anchorY: anchorY, phaseX: phaseX, phaseY: phaseY,
                                     cellWidth: w, cellHeight: h, rotation: rotation)
        return (placement, w, h)
    }
}

/// The catalog and one binding as Surface Studio shows them.
public struct SurfaceStudio: Sendable {
    public struct Family: Equatable, Sendable {
        public var name: String
        public var patterns: [TilePattern]
    }

    public enum ChannelState: String, Equatable, Sendable {
        /// The pattern uses the channel and a token is bound.
        case bound
        /// The pattern uses the channel and nothing is bound: the binding does not compile.
        case missing
        /// A token is bound that this pattern does not use. It is kept for a later switch back.
        case unused
    }

    public struct Channel: Equatable, Sendable {
        public var name: String
        public var token: TokenPath?
        public var state: ChannelState
    }

    public struct Binding: Equatable, Sendable {
        public var name: String
        public var pattern: TilePattern
        public var channels: [Channel]
        public var placement: TilePlacement
        public var missing: [String] { channels.filter { $0.state == .missing }.map(\.name) }
    }

    public static let channelNames = ["background", "primary", "secondary", "tertiary"]

    public let catalog: TileCatalog

    public init(catalog: TileCatalog? = nil) throws {
        self.catalog = try catalog ?? TileCatalog.bundled()
    }

    /// Every pattern, grouped by family in catalog order.
    public var families: [Family] {
        catalog.families.map { name in Family(name: name, patterns: catalog.patterns.filter { $0.family == name }) }
    }

    /// The channels a pattern needs, by name.
    public static func required(_ pattern: TilePattern) -> [String] {
        pattern.channels.map { channelNames[$0.rawValue] }
    }

    /// The state of one paint binding in a project's sources.
    public func binding(_ name: String, in sources: StyleProjectSources) throws -> Binding {
        guard let paint = sources.resources["paints"]?[name] else { throw StyleProjectError.paintNotFound(name) }
        let decoded = try JSONDecoder().decode(PaintBinding.self, from: JSONEncoder().encode(paint))
        let pattern = try catalog.pattern(decoded.pattern)
        let used = Self.required(pattern)
        var channels = used.map { channel in
            Channel(name: channel, token: decoded.channels[channel], state: decoded.channels[channel] == nil ? .missing : .bound)
        }
        for (channel, token) in decoded.channels.sorted(by: { $0.key < $1.key }) where !used.contains(channel) {
            channels.append(Channel(name: channel, token: token, state: .unused))
        }
        return Binding(
            name: name, pattern: pattern, channels: channels,
            placement: TilePlacement(
                anchorX: decoded.anchorX ?? 0, anchorY: decoded.anchorY ?? 0, phaseX: decoded.phaseX ?? 0,
                phaseY: decoded.phaseY ?? 0, rotation: decoded.rotation ?? 0))
    }
}
