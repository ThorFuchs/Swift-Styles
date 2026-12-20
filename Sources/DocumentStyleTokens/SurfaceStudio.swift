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
