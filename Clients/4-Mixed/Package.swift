// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
// Adapted for the Swift-Styles repository root.
import PackageDescription

// Client 4: mixed graph. Styles is required with default traits (FontResolution off)
// for the model target, and FontIntegration requires it with FontResolution on.
// SwiftPM unifies traits per package, so Styles builds with FontResolution here.
//
// SwiftPM 6.4.2 does not resolve this graph while Styles is unversioned (path or
// branch): Swift-Typography stays "unresolved". The integration test
// sets PROBE_ROOT_ENABLES_FONTRESOLUTION=1 so the root restates the trait.
//
// The root also requires Swift-Typography 0.3.x directly, as a diagram host does. The graph must then
// hold one Typography and one Fonts, and the facade's resolved faces are values of the host's own module.
import Foundation  // Context.environment

let rootEnablesFontResolution = Context.environment["PROBE_ROOT_ENABLES_FONTRESOLUTION"] == "1"

let package = Package(
    name: "MixedClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [
        .package(path: "../..", traits: rootEnablesFontResolution ? ["FontResolution"] : [.defaults]),
        .package(path: "FontIntegration"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.0"..<"0.4.0"),
    ],
    targets: [
        .target(name: "ModelOnly", dependencies: [.product(name: "DocumentStyles", package: "Swift-Styles")]),
        .target(name: "Renderer", dependencies: [.product(name: "FontIntegration", package: "FontIntegration")]),
        .target(name: "HostTypography", dependencies: [
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "FontIntegration", package: "FontIntegration"),
        ]),
        .testTarget(name: "MixedTests", dependencies: ["ModelOnly", "Renderer", "HostTypography"]),
    ],
    swiftLanguageModes: [.v6]
)
