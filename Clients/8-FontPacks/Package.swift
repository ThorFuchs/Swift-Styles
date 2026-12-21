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
        // The Swift-Fonts revision Swift-Typography 4f51934 pins (Fonts #29, runtime packs). Its sources,
        // projection and packs are identical to the merged main commit 24c97bf; only docs and CI differ.
        // SwiftPM refuses two revisions of one package, so the client takes Typography's.
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "b6f6d64e9667468b60346bb034009336c33412d9"),
        // Swift-Typography #25 merged: pack-aware resolution with `packNotLinked`.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "4f51934610c3d7223fb0d4957208cfa307bbbe08"),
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
