// SPDX-License-Identifier: Apache-2.0
// The host's own Typography 0.3.x next to the facade with FontResolution on. Both must be one module.
import FontIntegration
import Typography

/// The code role resolved by the host directly, by the same request the facade makes.
public func hostCodeFace() throws -> ResolvedFace {
    try FaceResolver.bundled().resolve(FaceRequest(.selector("mono.default"), weight: 400, size: 14, unit: .cssPixel))
}

/// The facade's resolution of the same role, typed as the host's `ResolvedFace`: this only compiles
/// when the facade and the host share one Typography module.
public func facadeCodeFace() throws -> ResolvedFace {
    try facadeFace("font.code")
}
