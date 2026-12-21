// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 7: real glyph fills. Swift-Typography shapes and outlines a line in an exact catalog face;
// Swift-Styles fills it with one tile surface and writes SVG. Needs HarfBuzz and FreeType on Linux.
let package = Package(
    name: "GlyphsClient",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "glyph-line", targets: ["glyph-line"])],
    dependencies: [
        .package(path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "4f51934610c3d7223fb0d4957208cfa307bbbe08"),
    ],
    targets: [
        .executableTarget(name: "glyph-line", dependencies: [
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            .product(name: "Typography", package: "Swift-Typography"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
