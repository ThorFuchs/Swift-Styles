// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 6: the Apple studio windows. A macOS app process opens two Style Studio windows on two
// documents that share the public Petrol style, drives them with key events and walks their
// accessibility tree. Default traits only; the font catalog is read from a local checkout when given.
#if os(macOS)
let ui: [Target.Dependency] = [
    .product(name: "DocumentStylesUI", package: "Swift-Styles"),
    .product(name: "FontLibrary", package: "Swift-Styles"),
    .product(name: "FontLibraryUI", package: "Swift-Styles"),
]
#else
let ui: [Target.Dependency] = []
#endif

let package = Package(
    name: "StudioUIClient",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "studio-ui-check", targets: ["studio-ui-check"])],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "studio-ui-check", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "DocumentStyles", package: "Swift-Styles"),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            .product(name: "ResourceDelivery", package: "Swift-Styles"),
        ] + ui),
    ],
    swiftLanguageModes: [.v6]
)
