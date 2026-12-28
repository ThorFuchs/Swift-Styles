#!/bin/bash
# Kann Xcode zwei Pakete bauen, die Produkte mit demselben Namen anbieten? Nur winzige Pakete über lokale Pfade:
# kein Netz, keine Versionen, keine Einträge in ~/.swiftpm/security/fingerprints.
# Usage: product-names.sh <new work folder>
#   same  Paket Neu bietet das Produkt Kit an, Paket Alt reicht es als Produkt Kit weiter
#   other Paket Neu nennt sein Produkt NewKit, das Modul heißt weiter Kit
set -uo pipefail
mkdir "$1" || exit 1
W=$(cd "$1" && pwd)
for v in same other; do
  d="$W/$v"; p=Kit; [ $v = same ] || p=NewKit
  mkdir -p "$d"/Neu/Sources/Kit "$d"/Alt/Sources/KitBridge "$d"/App/Sources/{UsesOld,UsesNew,Both}
  echo 'public struct Theme { public init() {} }' > "$d/Neu/Sources/Kit/Kit.swift"
  echo '@_exported import Kit' > "$d/Alt/Sources/KitBridge/Bridge.swift"
  printf 'import Kit\npublic let old = Theme.self\n' > "$d/App/Sources/UsesOld/A.swift"
  printf 'import Kit\npublic let new = Theme.self\n' > "$d/App/Sources/UsesNew/B.swift"
  printf 'import UsesNew\nimport UsesOld\npublic let same = old == new\n' > "$d/App/Sources/Both/C.swift"
  head='// swift-tools-version: 6.1
import PackageDescription
let package = Package('
  echo "$head name: \"Neu\", platforms: [.macOS(.v15), .iOS(.v18)], products: [.library(name: \"$p\", targets: [\"Kit\"])], targets: [.target(name: \"Kit\")])" > "$d/Neu/Package.swift"
  echo "$head name: \"Alt\", platforms: [.macOS(.v15), .iOS(.v18)], products: [.library(name: \"Kit\", targets: [\"KitBridge\"])], dependencies: [.package(path: \"../Neu\")], targets: [.target(name: \"KitBridge\", dependencies: [.product(name: \"$p\", package: \"Neu\")])])" > "$d/Alt/Package.swift"
  echo "$head name: \"App\", platforms: [.macOS(.v15), .iOS(.v18)], products: [.library(name: \"Both\", targets: [\"Both\"]), .library(name: \"OnlyOld\", targets: [\"UsesOld\"])], dependencies: [.package(path: \"../Alt\"), .package(path: \"../Neu\")], targets: [.target(name: \"UsesOld\", dependencies: [.product(name: \"Kit\", package: \"Alt\")]), .target(name: \"UsesNew\", dependencies: [.product(name: \"$p\", package: \"Neu\")]), .target(name: \"Both\", dependencies: [\"UsesOld\", \"UsesNew\"])])" > "$d/App/Package.swift"
  cd "$d/App" || exit 1
  if command -v xcodebuild > /dev/null; then
    for s in Both OnlyOld; do for t in 'platform=macOS,arch=arm64' 'generic/platform=iOS Simulator'; do
      if xcodebuild build -scheme $s -destination "$t" -derivedDataPath "$W/dd-$v" CODE_SIGNING_ALLOWED=NO > "$W/log" 2>&1
      then echo "PASS $v $s $t"; else echo "FAIL $v $s $t"; grep 'error' "$W/log" | sort -u | tail -2; fi
    done; done
  fi
  if swift build > "$W/log" 2>&1; then echo "PASS $v swift build"; else echo "FAIL $v swift build"; grep 'error' "$W/log" | head -3; fi
done
exit 0
