// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 16: exports a style in every format. Scripts/check-templates.sh packs the templates for word processors and
// opens each as a new document in LibreOffice.
let package = Package(
    name: "TemplatesClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "style-templates", dependencies: [
                .product(name: "DocumentStyles", package: "Swift-Styles"),
                .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            ])
    ],
    swiftLanguageModes: [.v6]
)
