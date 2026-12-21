// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Adapted from the product probe to include the library and Apple surfaces.
#if os(macOS)
let appleProducts: [Product] = [
    .library(name: "DocumentStylesUI", targets: ["DocumentStylesUI"]),
    .library(name: "FontLibraryUI", targets: ["FontLibraryUI"]),
]
let appleTargets: [Target] = [
    .target(name: "DocumentStylesUI", dependencies: [
        "DocumentStyles", "DocumentStyleTokens", "DesignTokensCore",
        .product(name: "ColorKit", package: "Swift-Color"),
        .product(name: "Paint", package: "Swift-Color"),
    ]),
    .target(name: "FontLibraryUI", dependencies: ["FontLibrary"]),
]
#else
let appleProducts: [Product] = []
let appleTargets: [Target] = []
#endif

let package = Package(
    name: "Swift-Styles",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "DesignTokensCore", targets: ["DesignTokensCore"]),
        .library(name: "DesignTokens", targets: ["DesignTokens"]),
        .library(name: "DocumentStyles", targets: ["DocumentStyles"]),
        .library(name: "DocumentStyleTokens", targets: ["DocumentStyleTokens"]),
        .library(name: "FontLibrary", targets: ["FontLibrary"]),
        .library(name: "DocumentMedia", targets: ["DocumentMedia"]),
    ] + appleProducts,
    traits: [
        .trait(name: "FontResolution",
               description: "Typography edge: TokenValue.font(FontReference), FontBindings and exact-face resolution."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.1.0"),
        // Pack-aware Typography (exact faces, `packNotLinked`). It brings Swift-Fonts b6f6d64. Consumers that pin
        // Typography by an older revision (the CT-D01 candidate in Swift-DesignTokens PR #6 pins 65d86b5) must move
        // to this revision in the same switch: SwiftPM refuses two revisions of one package.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git",
                 revision: "4f51934610c3d7223fb0d4957208cfa307bbbe08"),
    ],
    targets: [
        .target(name: "DocumentStyles"),
        .target(name: "DesignTokensCore", dependencies: [
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ], resources: [.copy("Resources")]),
        .target(name: "DocumentStyleTokens", dependencies: [
            "DocumentStyles", "DesignTokensCore",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
        .target(name: "DesignTokens", dependencies: [
            "DesignTokensCore",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "Typography", package: "Swift-Typography", condition: .when(traits: ["FontResolution"])),
        ], resources: [.copy("Resources")]),
        .testTarget(name: "DocumentStylesTests", dependencies: ["DocumentStyles"]),
        .testTarget(name: "DesignTokensCoreTests", dependencies: [
            "DesignTokensCore",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
        .testTarget(name: "DocumentStyleTokensTests", dependencies: [
            "DocumentStyleTokens",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
        .testTarget(name: "DesignTokensCompatibilityTests", dependencies: [
            "DesignTokens",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "Typography", package: "Swift-Typography", condition: .when(traits: ["FontResolution"])),
        ]),
        .target(name: "DocumentMedia", dependencies: ["DocumentStyles"]),
        .testTarget(name: "DocumentMediaTests", dependencies: ["DocumentMedia", "DocumentStyleTokens"]),
        .target(name: "FontLibrary", resources: [.copy("Resources/UnicodeBlocks-18.0.0.txt")]),
        .testTarget(name: "FontLibraryTests", dependencies: ["FontLibrary"]),
    ] + appleTargets,
    swiftLanguageModes: [.v6]
)
