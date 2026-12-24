// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 14: writes a theme as a LaTeX package with a sample document, in light and dark, with sections and chapters.
// Scripts/check-latex-theme.sh turns them into PDF and checks text, fonts and colors.
let package = Package(
    name: "LaTeXThemeClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "latex-theme", dependencies: [.product(name: "DocumentStyles", package: "Swift-Styles")])
    ],
    swiftLanguageModes: [.v6]
)
