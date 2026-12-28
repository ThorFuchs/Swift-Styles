#!/bin/bash
# Temporary. Prepares a client that uses the old and the new package name, before either version is public.
# This checkout stands in for Swift-Styles 1.3.0 and a commit of Swift-Style-Engine for 2.0.0.
# Usage: probe.sh <new work folder> <commit of Swift-Style-Engine>
set -euo pipefail
B=https://github.com/ThorFuchs
here=$(cd "$(dirname "$0")/../.." && pwd)
mkdir "$1"; W=$(cd "$1" && pwd); cd "$W"
git clone -q "$B/Swift-Style-Engine.git" Engine
git -C Engine checkout -q "$2"; git -C Engine tag 2.0.0
mkdir Bridge; cp -R "$here/Package.swift" "$here/Sources" "$here/Tests" Bridge/
git -C Bridge init -q; git -C Bridge add -A
git -C Bridge -c user.name=probe -c user.email=probe@localhost commit -qm Bridge; git -C Bridge tag 1.3.0
cp ~/.gitconfig git.cfg 2>/dev/null || : > git.cfg
git config -f git.cfg --add "url.file://$W/Engine.insteadOf" "$B/Swift-Style-Engine.git"
git config -f git.cfg --add "url.file://$W/Bridge.insteadOf" "$B/Swift-Styles.git"
mkdir -p Client/Sources/{OldName,NewName,Both,ProbeApp}; cd Client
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
    name: "Client", platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "Both", targets: ["Both"]), .executable(name: "ProbeApp", targets: ["ProbeApp"])],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", "1.2.0"..<"2.0.0", traits: ["FontResolution"]),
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
