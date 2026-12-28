// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// This package only passes on the products of Swift-Style-Engine, for packages that still ask for Swift-Styles.
// Each product keeps its name. Its target has another one, because SwiftPM refuses two targets with the same name
// in one graph, and re-exports the module, so `import DocumentStyles` works as before.
var modules = [
    "DesignTokensCore", "DesignTokens", "DocumentStyles", "DocumentStyleTokens", "FontLibrary", "DocumentMedia",
    "ResourceDelivery",
]
#if os(macOS)
modules += ["DocumentStylesUI", "FontLibraryUI", "PaperAndGlass", "DocumentSharing"]
#endif

let package = Package(
    name: "Swift-Styles",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: modules.map { .library(name: $0, targets: [$0 + "Bridge"]) },
    traits: [
        .trait(name: "FontResolution", description: "Turns on the trait of the same name in Swift-Style-Engine."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(
            url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0",
            traits: [.trait(name: "FontResolution", condition: .when(traits: ["FontResolution"]))]),
    ],
    targets: modules.map {
        .target(name: $0 + "Bridge", dependencies: [.product(name: $0, package: "Swift-Style-Engine")])
    } + [
        .testTarget(name: "BridgeTests", dependencies: modules.map { .target(name: $0 + "Bridge") }),
    ],
    swiftLanguageModes: [.v6]
)
