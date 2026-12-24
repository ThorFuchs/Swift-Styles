// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 15: writes a theme as the styles of a Word document and an OpenDocument text with a sample, in light and dark,
// and the same sample as HTML. Scripts/check-office-theme.sh turns them into PDF and checks text, fonts and colors.
let package = Package(
    name: "OfficeThemeClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "office-theme", dependencies: [.product(name: "DocumentStyles", package: "Swift-Styles")])
    ],
    swiftLanguageModes: [.v6]
)
