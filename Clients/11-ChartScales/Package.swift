// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import Foundation  // Context.environment
import PackageDescription

// Client 11: chart scale colours as a chart package uses them, without SwiftUI or Charts.
//   default                  fetches Swift-Color only
//   --traits FontResolution  the same with the font trait of Swift-Styles on; the colours do not change
// Give each configuration its own --scratch-path.
//
// SWIFT_STYLES_REVISION=<commit> takes Swift-Styles from GitHub at that commit instead of this checkout.
let styles = "https://github.com/ThorFuchs/Swift-Styles.git"
let traits: Set<Package.Dependency.Trait> = [.trait(name: "FontResolution", condition: .when(traits: ["FontResolution"]))]
let revision = Context.environment["SWIFT_STYLES_REVISION"] ?? ""

let package = Package(
    name: "ChartScalesClient",
    platforms: [.macOS(.v15)],
    traits: [
        .trait(name: "FontResolution", description: "Turn on the font trait of Swift-Styles."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        revision.isEmpty ? .package(path: "../..", traits: traits) : .package(url: styles, revision: revision, traits: traits),
    ],
    targets: [
        .executableTarget(name: "chart-scales", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "DesignTokens", package: "Swift-Styles", condition: .when(traits: ["FontResolution"])),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
