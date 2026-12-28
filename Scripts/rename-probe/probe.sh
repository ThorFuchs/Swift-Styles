#!/bin/bash
# Tries the rename of Swift-Styles without changing anything public: published packages keep asking for
# Swift-Styles, the client asks for Swift-Style-Engine. Local tags and git mirrors exist only in the work folder.
# Usage: bridge-probe.sh <new work folder>
set -euo pipefail
W=$1; [ ! -e "$W" ] || { echo "$W exists"; exit 1; }
mkdir -p "$W"; W=$(cd "$W" && pwd); cd "$W"
B=https://github.com/ThorFuchs
commit() { git -C "$1" add -A; git -C "$1" -c user.name=probe -c user.email=probe@localhost commit -qm "$2"; git -C "$1" -c tag.gpgsign=false tag "$3"; }
git clone -q $B/Swift-Styles.git Engine; git -C Engine checkout -q 1.2.0
cp -R Engine Bridge
perl -pi -e 's/name: "Swift-Styles",/name: "Swift-Style-Engine",/' Engine/Package.swift; commit Engine "New name" 2.0.0
P="DesignTokensCore DesignTokens DocumentStyles DocumentStyleTokens FontLibrary DocumentMedia ResourceDelivery"
A="DocumentStylesUI FontLibraryUI PaperAndGlass DocumentSharing"
rm -rf Bridge/Sources Bridge/Tests Bridge/Clients
for p in $P $A; do mkdir -p Bridge/Sources/${p}Bridge; echo "@_exported import $p" > Bridge/Sources/${p}Bridge/Bridge.swift; done
{
cat <<'S'
// swift-tools-version: 6.1
import PackageDescription
S
q() { for p in "$@"; do printf '"%s", ' $p; done; }
echo "var modules = [$(q $P)]"
echo "#if os(macOS)"; echo "modules += [$(q $A)]"; echo "#endif"
cat <<'S'
let package = Package(
    name: "Swift-Styles",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: modules.map { .library(name: $0, targets: [$0 + "Bridge"]) },
    traits: [.trait(name: "FontResolution"), .default(enabledTraits: [])],
    dependencies: [.package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0",
        traits: [.trait(name: "FontResolution", condition: .when(traits: ["FontResolution"]))])],
    targets: modules.map { .target(name: $0 + "Bridge", dependencies: [.product(name: $0, package: "Swift-Style-Engine")]) }
)
S
} > Bridge/Package.swift
commit Bridge "Bridge" 1.3.0
cp ~/.gitconfig git.cfg 2>/dev/null || : > git.cfg
for pair in Swift-Style-Engine:Engine Swift-Styles:Bridge; do
  git config -f git.cfg --add "url.file://$W/${pair#*:}.insteadOf" "$B/${pair%:*}.git"
done
mkdir -p Client/Sources/OldName Client/Sources/NewName Client/Sources/ProbeApp
cat > Client/Package.swift <<'S'
// swift-tools-version: 6.1
import PackageDescription
var old: [Target.Dependency] = [.product(name: "DocumentStyles", package: "Swift-Styles")]
var new: [Target.Dependency] = [.product(name: "DocumentStyles", package: "Swift-Style-Engine"), .product(name: "DesignTokens", package: "Swift-Style-Engine")]
#if os(macOS)
old += ["DocumentStylesUI", "FontLibraryUI", "PaperAndGlass", "DocumentSharing"].map { .product(name: $0, package: "Swift-Styles") }
new += ["DocumentStylesUI", "PaperAndGlass"].map { .product(name: $0, package: "Swift-Style-Engine") }
#endif
let package = Package(name: "Client", platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.executable(name: "ProbeApp", targets: ["ProbeApp"])],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", "1.2.0"..<"2.0.0", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", exact: "0.14.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Chart-Graphics.git", exact: "0.9.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Composition-Graphics.git", exact: "0.11.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Markdown-Engine.git", exact: "1.0.0-rc.3"),
    ],
    targets: [
        .target(name: "OldName", dependencies: old),
        .target(name: "NewName", dependencies: new),
        .executableTarget(name: "ProbeApp", dependencies: ["OldName", "NewName",
            .product(name: "Diagrams", package: "Swift-Diagram-Engine"),
            .product(name: "ChartGraphicsStyles", package: "Swift-Chart-Graphics"),
            .product(name: "CompositionTokens", package: "Swift-Composition-Graphics"),
            .product(name: "SwiftMDTypst", package: "Swift-Markdown-Engine")]),
    ])
S
cat > Client/Sources/OldName/Old.swift <<'S'
import DocumentStyles
#if canImport(SwiftUI)
import DocumentStylesUI
import FontLibraryUI
import PaperAndGlass
import DocumentSharing
#endif
public let oldCount = BuiltinThemes.readerPresets.count
public let oldType = ObjectIdentifier(StyleTheme.self)
S
cat > Client/Sources/NewName/New.swift <<'S'
import DocumentStyles
import DesignTokens
#if canImport(SwiftUI)
import DocumentStylesUI
import PaperAndGlass
#endif
public let newCount = BuiltinThemes.readerPresets.count
public let newType = ObjectIdentifier(StyleTheme.self)
S
cat > Client/Sources/ProbeApp/main.swift <<'S'
import ChartGraphicsStyles
import CompositionTokens
import DesignTokens
import Diagrams
import NewName
import OldName
import SwiftMDTypst
precondition(oldType == newType, "two copies of DocumentStyles")
print("one copy of DocumentStyles, presets:", oldCount, newCount)
S
echo "ready: export GIT_CONFIG_GLOBAL=$W/git.cfg and build $W/Client"
# LIGHT=1: without the engines, whose manifests need Swift 6.4.
if [ -n "${LIGHT:-}" ]; then
  perl -ni -e 'print unless /Swift-(Diagram-Engine|Chart-Graphics|Composition-Graphics|Markdown-Engine)\.git/' Client/Package.swift
  perl -pi -e 's/^    targets: \[$/    targets: [/; s/\.product\(name: "Diagrams", package: "Swift-Diagram-Engine"\),/.product(name: "TemporalDesign", package: "Swift-Temporal-Graphics")]),/; $_ = "" if /package: "Swift-(Chart-Graphics|Composition-Graphics|Markdown-Engine)"/; s/^(        \.package\(url: .*Swift-Style-Engine\.git.*)$/$1\n        .package(url: "https:\/\/github.com\/ThorFuchs\/Swift-Temporal-Graphics.git", exact: "0.6.1"),/' Client/Package.swift
  perl -ni -e 'print unless /^import (ChartGraphicsStyles|CompositionTokens|SwiftMDTypst)$/' Client/Sources/ProbeApp/main.swift
  perl -pi -e 's/^import Diagrams$/import TemporalDesign/' Client/Sources/ProbeApp/main.swift
fi
