// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import Foundation  // Context.environment
import PackageDescription

// Client 10: the diagram profile as a diagram host uses it, in three configurations of one manifest.
//   default                  the portable theme and roles; fetches Swift-Color only
//   --traits FontResolution  all eight roles to exact faces, with the released Typography and Fonts
//   --traits SansPack        the same with the opt-in Sans pack, for sans.rounded
// Give each configuration its own --scratch-path: Swift-Fonts finds linked packs by their bundles in
// the build directory, so a shared one would make the pack look linked.
//
// SWIFT_STYLES_REVISION=<commit> takes Swift-Styles from GitHub at that commit instead of this checkout,
// so a copy of this directory works anywhere.
let styles = "https://github.com/ThorFuchs/Swift-Styles.git"
let traits: Set<Package.Dependency.Trait> = [.trait(name: "FontResolution", condition: .when(traits: ["FontResolution"]))]
let revision = Context.environment["SWIFT_STYLES_REVISION"] ?? ""

let package = Package(
    name: "DiagramProfileClient",
    platforms: [.macOS(.v15)],
    traits: [
        .trait(name: "FontResolution", description: "Resolve the profile's roles to exact faces."),
        .trait(name: "SansPack", description: "Link the opt-in Sans pack of Swift-Fonts.", enabledTraits: ["FontResolution"]),
        .default(enabledTraits: []),
    ],
    dependencies: [
        revision.isEmpty ? .package(path: "../..", traits: traits) : .package(url: styles, revision: revision, traits: traits),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.2"..<"0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", "0.3.1"..<"0.4.0"),
    ],
    targets: [
        .executableTarget(name: "diagram-profile", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "DesignTokens", package: "Swift-Styles", condition: .when(traits: ["FontResolution"])),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles", condition: .when(traits: ["FontResolution"])),
            .product(name: "Typography", package: "Swift-Typography", condition: .when(traits: ["FontResolution"])),
            .product(name: "Fonts", package: "Swift-Fonts", condition: .when(traits: ["FontResolution"])),
            .product(name: "FontPackSans", package: "Swift-Fonts", condition: .when(traits: ["SansPack"])),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
