#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Swift-DesignTokens 0.3.0 next to the Swift-Styles compatibility facade, in separate builds, so the two
# providers of the module name `DesignTokens` never meet in one process:
#   1. the 0.3.0 package's own tests in its own scratch path;
#   2. the same test files, unchanged, against the facade (FontResolution on) in a temporary package;
#   3. both public APIs from symbol graphs, with what the facade adds and what it lacks;
#   4. the four bundled JSON resources byte for byte.
# Usage: compare-designtokens.sh <Swift-DesignTokens checkout at 0.3.0> <work directory>
set -euo pipefail
legacy=$(cd "$1" && pwd)
work=$(mkdir -p "$2" && cd "$2" && pwd)
styles=$(cd "$(dirname "$0")/.." && pwd)

echo "== 1. Swift-DesignTokens $(git -C "$legacy" describe --tags --always) on its own"
swift test --package-path "$legacy" --scratch-path "$work/legacy" 2>&1 | tee "$work/legacy.log" | grep -E "Test run with|error:" || true
grep -q "Test run with .* passed" "$work/legacy.log"

echo "== 2. the same tests against the facade"
contract="$work/contract"
rm -rf "$contract" && mkdir -p "$contract/Tests/ContractTests"
cp "$legacy"/Tests/DesignTokensTests/*.swift "$contract/Tests/ContractTests/"
cat > "$contract/Package.swift" <<MANIFEST
// swift-tools-version: 6.1
import PackageDescription
let package = Package(
    name: "FacadeContract",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "$styles", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.1"..<"0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.0"),
    ],
    targets: [.testTarget(name: "ContractTests", dependencies: [
        .product(name: "DesignTokens", package: "Swift-Styles"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "ColorKit", package: "Swift-Color"),
    ])],
    swiftLanguageModes: [.v6]
)
MANIFEST
# The legacy tests use `@testable import DesignTokens`; the facade is checked through its public API.
sed -i.orig 's/^@testable import DesignTokens/import DesignTokens/' "$contract"/Tests/ContractTests/*.swift
rm -f "$contract"/Tests/ContractTests/*.orig
swift test --package-path "$contract" --scratch-path "$work/facade" 2>&1 | tee "$work/facade.log" | grep -E "Test run with|error:|✘" || true
grep -q "Test run with .* passed" "$work/facade.log"
legacy_count=$(grep -oE "Test run with [0-9]+ tests" "$work/legacy.log" | tail -1)
facade_count=$(grep -oE "Test run with [0-9]+ tests" "$work/facade.log" | tail -1)
echo "0.3.0: $legacy_count; facade: $facade_count"
[ "$legacy_count" = "$facade_count" ]

echo "== 3. public API"
swift build --package-path "$legacy" --scratch-path "$work/legacy" -Xswiftc -emit-symbol-graph \
  -Xswiftc -emit-symbol-graph-dir -Xswiftc "$work/symbols-legacy" > /dev/null
swift build --traits FontResolution --package-path "$styles" --scratch-path "$work/styles" --target DesignTokens \
  -Xswiftc -emit-symbol-graph -Xswiftc -emit-symbol-graph-dir -Xswiftc "$work/symbols-facade" > /dev/null
python3 "$styles/Scripts/compare-symbols.py" "$work/symbols-legacy" "$work/symbols-facade"

echo "== 4. resources"
for name in ct-d01-font-bindings ct-d01-typography x07b-bindings x07b-resolver; do
  ours="$styles/Sources/DesignTokensCore/Resources/$name.json"
  [ -f "$ours" ] || ours="$styles/Sources/DesignTokens/Resources/$name.json"
  cmp "$legacy/Sources/DesignTokens/Resources/$name.json" "$ours"
  echo "same  $name.json  $(sha256sum "$ours" | cut -c1-16)"
done
