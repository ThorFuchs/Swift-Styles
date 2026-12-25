// SPDX-License-Identifier: Apache-2.0
// A gradient with 2 to 6 colors as an editor changes it. A theme holds two colors from left to right;
// apps with richer backgrounds of their own keep this value. Colors between the stops come from
// Swift-Color's `ColorGradient`.
import ColorKit
import Foundation
import Paint

public struct StudioGradient: Codable, Hashable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Identifiable, Sendable {
        case linear, radial
        public var id: String { rawValue }
        public var title: String { self == .linear ? "Linear" : "Radial" }
    }

    public struct Stop: Codable, Hashable, Sendable {
        /// 0…1.
        public var position: Double
        /// `#RRGGBB`.
        public var color: String

        public init(position: Double, color: String) {
            self.position = position
            self.color = color
        }
    }

    public enum Invalid: Error, Equatable, Sendable {
        /// 2 to 6 stops.
        case stopCount(Int)
        /// Stops start at 0, end at 1 and increase.
        case positions
        case color(String)
        case geometry
    }

    public static let stopCounts = 2...6

    public var shape: Shape
    public var stops: [Stop]
    /// Clockwise degrees of a linear gradient. 0 runs from left to right.
    public var angle: Double
    /// The center of a radial gradient as fractions of the box, y down.
    public var centerX: Double
    public var centerY: Double
    /// The radius as a fraction of the box, as Swift-Color's presets have it: an ellipse in a box that isn't square.
    public var radius: Double

    public init(shape: Shape = .linear, stops: [Stop], angle: Double = 0, centerX: Double = 0.5, centerY: Double = 0.5,
                radius: Double = 0.5) {
        self.shape = shape
        self.stops = stops
        self.angle = angle
        self.centerX = centerX
        self.centerY = centerY
        self.radius = radius
    }

    /// Colors at equal distances.
    public init(shape: Shape = .linear, colors: [String], angle: Double = 0) {
        let last = Double(max(1, colors.count - 1))
        self.init(shape: shape, stops: colors.enumerated().map { Stop(position: Double($0) / last, color: $1) }, angle: angle)
    }

    /// One of Swift-Color's presets, or `nil` for an angular one, which this value doesn't hold.
    public init?(_ preset: GradientPreset) {
        let stops = preset.stops.compactMap { stop in
            (try? stop.color.rgbColor(mapping: .reduceChroma)).map {
                Stop(position: stop.position, color: StudioColor.hex($0.channels))
            }
        }
        guard Self.stopCounts.contains(stops.count) else { return nil }
        switch preset.geometry {
        case .linear(let a, let b):
            self.init(stops: stops, angle: atan2(b.y - a.y, b.x - a.x) * 180 / .pi)
        case .radial(let center, 0, let radius):
            self.init(shape: .radial, stops: stops, centerX: center.x, centerY: center.y, radius: radius)
        default:
            return nil
        }
    }

    /// The gradient with uppercase colors, or why it isn't valid. Nothing is repaired.
    public func validated() throws(Invalid) -> StudioGradient {
        guard Self.stopCounts.contains(stops.count) else { throw .stopCount(stops.count) }
        guard stops.first?.position == 0, stops.last?.position == 1,
              zip(stops, stops.dropFirst()).allSatisfy({ $0.position < $1.position }) else { throw .positions }
        guard angle.isFinite, (0...1).contains(centerX), (0...1).contains(centerY), radius > 0, radius <= 2 else { throw .geometry }
        var result = self
        for (index, stop) in stops.enumerated() {
            guard let rgb = StudioColor.components(stop.color) else { throw .color(stop.color) }
            result.stops[index].color = StudioColor.hex(rgb)
        }
        return result
    }

    /// Swift-Color's ramp, mixed in encoded sRGB as CSS does by default. `nil` when the stops aren't valid.
    public var ramp: ColorGradient? {
        guard let valid = try? validated() else { return nil }
        let stops = valid.stops.compactMap { stop in
            ColorKit.Color(hex: stop.color).map { ColorGradient.Stop($0, at: stop.position) }
        }
        return try? ColorGradient(stops: stops, interpolation: .srgb)
    }

    /// The color at a position along the gradient.
    public func color(at position: Double) -> String? {
        ramp.map { StudioColor.hex($0.sample(at: position).color.components(in: .srgb)) }
    }

    /// Where a linear gradient starts and ends in the unit box. At 45 degrees it runs from corner to corner.
    public var line: (start: PaintPoint, end: PaintPoint) {
        let x = cos(angle * .pi / 180), y = sin(angle * .pi / 180)
        let reach = (abs(x) + abs(y)) / 2
        return (PaintPoint(x: 0.5 - x * reach, y: 0.5 - y * reach), PaintPoint(x: 0.5 + x * reach, y: 0.5 + y * reach))
    }

    /// Adds a stop in the middle of the widest gap, with the color that is there already, and returns
    /// its index. The gradient looks the same until the stop is changed.
    @discardableResult
    public mutating func insertStop() -> Int? {
        guard stops.count < Self.stopCounts.upperBound else { return nil }
        let gaps = zip(stops, stops.dropFirst()).map { $1.position - $0.position }
        guard let widest = gaps.max(), let index = gaps.firstIndex(of: widest) else { return nil }
        let position = stops[index].position + widest / 2
        guard let color = color(at: position) else { return nil }
        stops.insert(Stop(position: position, color: color), at: index + 1)
        return index + 1
    }

    /// Removes a stop between the ends.
    public mutating func removeStop(at index: Int) {
        guard index > 0, index < stops.count - 1 else { return }
        stops.remove(at: index)
    }

    /// Moves a stop between its neighbors, at least 0.01 from each. Both ends stay.
    public mutating func moveStop(at index: Int, to position: Double) {
        guard index > 0, index < stops.count - 1, position.isFinite else { return }
        let low = stops[index - 1].position + 0.01, high = stops[index + 1].position - 0.01
        guard low <= high else { return }
        stops[index].position = min(high, max(low, position))
    }

    public mutating func reverse() {
        stops = stops.reversed().map { Stop(position: 1 - $0.position, color: $0.color) }
    }

    /// The lowest contrast of a text color anywhere along the gradient, from 33 places.
    public func contrast(with text: String) -> Double? {
        ramp?.samples(count: 33).compactMap {
            StudioColor.contrast(text, StudioColor.hex($0.color.components(in: .srgb)))
        }.min()
    }
}
