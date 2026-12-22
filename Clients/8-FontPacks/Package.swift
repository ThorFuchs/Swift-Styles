// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 8: an opt-in font pack. It links the base Fonts bundle and the Sans pack from Swift-Fonts,
// hands both locations to Font Studio and checks a packed face against Swift-Typography, which
// resolves the same exact face. Swift-Fonts and Swift-Typography are pinned together here; the
// Swift-Styles package and its model tests stay free of font files.
let package = Package(
    name: "FontPacksClient",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "font-packs", targets: ["font-packs"])],
    dependencies: [
        .package(path: "../.."),
        // Swift-Fonts 0.3.1 (runtime packs; sans.rounded is Comfortaa), inside the range Swift-Typography 0.3.1
        // declares. Both come from tags, so the client and Typography resolve one Fonts version; SwiftPM refuses
        // two revisions of one package.
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", "0.3.1"..<"0.4.0"),
        // Swift-Typography 0.3.1: pack-aware resolution with `packNotLinked` and exact identities, on Fonts 0.3.x.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.1"..<"0.4.0"),
    ],
    targets: [
        .executableTarget(name: "font-packs", dependencies: [
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "FontPackSans", package: "Swift-Fonts"),
            .product(name: "Typography", package: "Swift-Typography"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
