// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 11: writes the built-in page styles with a sample document for Typst, LaTeX, WeasyPrint and Chromium.
// Scripts/check-page-style.sh turns them into PDF and measures the pages.
let package = Package(
    name: "PageStyleClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "page-style", dependencies: [.product(name: "DocumentStyles", package: "Swift-Styles")])
    ],
    swiftLanguageModes: [.v6]
)
