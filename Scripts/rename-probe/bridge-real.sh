#!/bin/bash
# Baut mit Xcode eine kleine App, die Swift-Style-Engine 2.0.0 (veröffentlicht) direkt und über die Brücke nutzt.
# Die Brücke liegt als lokaler Pfad daneben, deshalb entsteht keine erfundene Version und kein Fingerprint.
# Usage: bridge-real.sh <new work folder> [<commit of Swift-Styles>]
set -uo pipefail
mkdir "$1" || exit 1
W=$(cd "$1" && pwd); cd "$W" || exit 1
git clone -q https://github.com/ThorFuchs/Swift-Styles.git Swift-Styles || exit 1
git -C Swift-Styles checkout -q "${2:-84b6a93277773c7d40c206fc4c13ad4f7cce96f6}" || exit 1
mkdir -p App/Sources/{OldName,NewName,Both,ProbeApp}; cd App || exit 1
cat > Package.swift <<'S'
// swift-tools-version: 6.1
import PackageDescription
var old: [Target.Dependency] = [.product(name: "DocumentStyles", package: "Swift-Styles")]
var new: [Target.Dependency] = [
    .product(name: "DocumentStyles", package: "Swift-Style-Engine"), .product(name: "DesignTokens", package: "Swift-Style-Engine"),
]
#if os(macOS)
let apple = ["DocumentStylesUI", "FontLibraryUI", "PaperAndGlass", "DocumentSharing"]
old += apple.map { .product(name: $0, package: "Swift-Styles") }
new += apple.map { .product(name: $0, package: "Swift-Style-Engine") }
#endif
let package = Package(
    name: "App", platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "Both", targets: ["Both"]), .library(name: "OnlyOld", targets: ["OldName"]),
        .library(name: "OnlyNew", targets: ["NewName"]), .executable(name: "ProbeApp", targets: ["ProbeApp"]),
    ],
    dependencies: [
        .package(path: "../Swift-Styles", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0", traits: ["FontResolution"]),
        // Published, unchanged, asks for Swift-Styles.
        .package(url: "https://github.com/ThorFuchs/Swift-Temporal-Graphics.git", exact: "0.6.1"),
    ],
    targets: [
        .target(name: "OldName", dependencies: old), .target(name: "NewName", dependencies: new),
        .target(name: "Both", dependencies: ["OldName", "NewName", .product(name: "TemporalDesign", package: "Swift-Temporal-Graphics")]),
        .executableTarget(name: "ProbeApp", dependencies: ["Both"]),
    ])
S
for n in Old New; do
{ cat <<'S'
import DocumentStyles
#if canImport(SwiftUI)
import DocumentSharing
import DocumentStylesUI
import FontLibraryUI
import PaperAndGlass
#endif
S
echo "public let type$n = ObjectIdentifier(StyleTheme.self)"
echo "public let count$n = BuiltinThemes.readerPresets.count"; } > Sources/${n}Name/$n.swift
done
cat > Sources/Both/Both.swift <<'S'
import NewName
import OldName
import TemporalDesign
public func check() {
    precondition(typeOld == typeNew, "two copies of DocumentStyles")
    print("one copy of DocumentStyles, presets:", countOld, countNew)
}
S
printf 'import Both\ncheck()\n' > Sources/ProbeApp/main.swift
command -v xcodebuild > /dev/null || { swift run ProbeApp; exit; }
xcodebuild -version
for s in OnlyOld Both ProbeApp; do for t in 'platform=macOS,arch=arm64' 'generic/platform=iOS Simulator'; do
  if xcodebuild build -scheme $s -destination "$t" -derivedDataPath "$W/dd" CODE_SIGNING_ALLOWED=NO > "$W/log" 2>&1
  then echo "PASS $s $t"; else echo "FAIL $s $t"; grep 'error' "$W/log" | sort -u | head -4; fi
done; done
"$W/dd/Build/Products/Debug/ProbeApp"
