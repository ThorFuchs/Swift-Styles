// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 9: the foundation resolved with Swift-Color's bundled colour catalogue, written out so that
// Scripts/check-foundation.py can compare every path and value with the Graphics-Design source.
let package = Package(
    name: "FoundationClient",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "foundation-dump", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
