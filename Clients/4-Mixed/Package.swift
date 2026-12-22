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
import Foundation  // Context.environment

let rootEnablesFontResolution = Context.environment["PROBE_ROOT_ENABLES_FONTRESOLUTION"] == "1"

let package = Package(
    name: "MixedClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [
        .package(path: "../..", traits: rootEnablesFontResolution ? ["FontResolution"] : [.defaults]),
        .package(path: "FontIntegration"),
    ],
    targets: [
        .target(name: "ModelOnly", dependencies: [.product(name: "DocumentStyles", package: "Swift-Styles")]),
        .target(name: "Renderer", dependencies: [.product(name: "FontIntegration", package: "FontIntegration")]),
        .testTarget(name: "MixedTests", dependencies: ["ModelOnly", "Renderer"]),
    ],
    swiftLanguageModes: [.v6]
)
