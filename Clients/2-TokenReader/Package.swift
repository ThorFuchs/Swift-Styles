// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
// Adapted for the Swift-Styles repository root.
import PackageDescription

// Client 2: portable token reader plus the document-role adapter, default traits.
let package = Package(
    name: "TokenReaderClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(path: "../..")],
    targets: [
        .target(name: "TokenReaderClient", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
        ]),
        .testTarget(name: "TokenReaderClientTests", dependencies: ["TokenReaderClient"]),
    ],
    swiftLanguageModes: [.v6]
)
