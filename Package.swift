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
        "DocumentStyles", "DocumentStyleTokens", "DesignTokensCore", "ResourceDelivery",
        .product(name: "ColorKit", package: "Swift-Color"),
        .product(name: "Paint", package: "Swift-Color"),
    ]),
    .target(name: "FontLibraryUI", dependencies: ["FontLibrary", "ResourceDelivery"]),
    .testTarget(name: "FontLibraryUITests", dependencies: ["FontLibraryUI"]),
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
        .library(name: "ResourceDelivery", targets: ["ResourceDelivery"]),
    ] + appleProducts,
    traits: [
        .trait(name: "FontResolution",
               description: "Typography edge: TokenValue.font(FontReference), FontBindings and exact-face resolution."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.0"),
        // Typography from 0.3.1 up to 1.0.0 (exact faces, `packNotLinked`, named instances on the exact path). A range
        // that ends at the next minor would keep every host of this package from a newer Typography.
        // It brings Swift-Fonts 0.3.x (0.3.1: sans.rounded is Comfortaa). A host that also requires Typography
        // 0.3.x resolves one provider. Consumers that pin Typography by a bare revision must move to a tag in the
        // same switch: SwiftPM refuses two revisions of one package.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", from: "0.3.1"),
        // Packs templates for Word and OpenDocument. Only DocumentStyleTokens uses it, and only ZIPFormat, which needs
        // nothing but Foundation.
        .package(url: "https://github.com/ThorFuchs/Swift-ZIP.git", from: "0.1.0"),
    ],
    targets: [
        .target(name: "DocumentStyles"),
        .target(name: "DesignTokensCore", dependencies: [
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ], resources: [.copy("TokenData")]),
        .target(name: "DocumentStyleTokens", dependencies: [
            "DocumentStyles", "DesignTokensCore",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "ZIPFormat", package: "Swift-ZIP"),
        ]),
        .target(name: "DesignTokens", dependencies: [
            "DesignTokensCore",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "Typography", package: "Swift-Typography", condition: .when(traits: ["FontResolution"])),
        ], resources: [.copy("TokenData")]),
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
            .product(name: "ZIPFormat", package: "Swift-ZIP"),
        ]),
        .testTarget(name: "DesignTokensCompatibilityTests", dependencies: [
            "DesignTokens",
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "Typography", package: "Swift-Typography", condition: .when(traits: ["FontResolution"])),
        ]),
        .target(name: "DocumentMedia", dependencies: ["DocumentStyles"]),
        .testTarget(name: "DocumentMediaTests", dependencies: ["DocumentMedia", "DocumentStyleTokens"]),
        .target(name: "ResourceDelivery", dependencies: ["DocumentStyles"]),
        .testTarget(name: "ResourceDeliveryTests", dependencies: ["ResourceDelivery"]),
        .target(name: "FontLibrary", resources: [.copy("Resources/UnicodeBlocks-18.0.0.txt")]),
        .testTarget(name: "FontLibraryTests", dependencies: ["FontLibrary"]),
    ] + appleTargets,
    swiftLanguageModes: [.v6]
)
