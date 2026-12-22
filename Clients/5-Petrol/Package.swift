// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 5: the executable document-profile client. It edits the public Petrol example,
// saves and reopens it, and writes CSS, Typst and a resource protocol for each step.
// Default traits only: no Typography, no font provider, no network.
let package = Package(
    name: "PetrolClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [.executable(name: "petrol-styles", targets: ["petrol-styles"])],
    dependencies: [.package(path: "../..")],
    targets: [
        .target(name: "PetrolScenario", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "DocumentStyles", package: "Swift-Styles"),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
        ]),
        .executableTarget(name: "petrol-styles", dependencies: ["PetrolScenario"]),
        .testTarget(name: "PetrolScenarioTests", dependencies: ["PetrolScenario"]),
    ],
    swiftLanguageModes: [.v6]
)
