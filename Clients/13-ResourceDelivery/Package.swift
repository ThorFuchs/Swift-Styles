// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 13: a host that links no font pack and loads single families from a file server. It hands
// them to Swift-Fonts, Font Studio and Swift-Typography, which all resolve the same exact faces.
let package = Package(
    name: "ResourceDeliveryClient",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "resource-delivery", targets: ["resource-delivery"])],
    dependencies: [
        .package(path: "../.."),
        // The first Swift-Fonts with `FontCatalog.adding(families:)` and `FontLibrary.deliveryIndex`. Not in a
        // tag yet; as a root requirement the revision replaces the range Swift-Typography declares.
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "962f9a505669fdf5622699177e9bf5e3ed0f950e"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.1"..<"0.4.0"),
    ],
    targets: [
        .executableTarget(name: "resource-delivery", dependencies: [
            .product(name: "ResourceDelivery", package: "Swift-Styles"),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "Typography", package: "Swift-Typography"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
