#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs the two external DocumentMedia clients against this checkout instead of the Swift-Styles revision
# they pin. Only their Swift-Styles dependency is redirected; their sources and other pins stay as they are.
# Usage: check-media-clients.sh <Swift-Illustrations checkout> <Swift-Stickers checkout> <work directory>
set -euo pipefail
work=$(mkdir -p "$3" && cd "$3" && pwd)
styles=$(cd "$(dirname "$0")/.." && pwd)
# The clients name the package "Swift-Styles", so the redirected path must end in that name.
ln -sfn "$styles" "$work/Swift-Styles"
redirect() {  # <source client directory> <copy>
  rm -rf "$2" && cp -R "$1" "$2" && rm -f "$2/Package.resolved"
  python3 - "$2/Package.swift" "$work/Swift-Styles" <<'PY'
import re, sys
path, styles = sys.argv[1], sys.argv[2]
text = open(path).read()
new, n = re.subn(r'\.package\(\s*url: "https://github.com/ThorFuchs/Swift-Styles\.git",\s*revision: "([0-9a-f]+)"\)',
                 f'.package(path: "{styles}")', text)
if n != 1:
    sys.exit(f"{path}: expected one Swift-Styles revision pin, found {n}")
print(f"{path}: Swift-Styles {re.search(r'revision: \"([0-9a-f]+)\"', text).group(1)[:9]} -> this checkout")
open(path, "w").write(new)
PY
}
illustrations=$(cd "$1" && pwd); stickers=$(cd "$2" && pwd)
echo "== Swift-Illustrations $(git -C "$illustrations" rev-parse --short HEAD), Clients/3-DocumentMedia"
# The client refers to its own package as ../..; keep that layout in the copy.
mkdir -p "$work/ill/Clients"
for entry in "$illustrations"/*; do [ "$(basename "$entry")" = Clients ] || ln -sfn "$entry" "$work/ill/"; done
redirect "$illustrations/Clients/3-DocumentMedia" "$work/ill/Clients/3-DocumentMedia"
swift test --package-path "$work/ill/Clients/3-DocumentMedia" --scratch-path "$work/s-ill" 2>&1 | tee "$work/ill.log" \
  | grep -E "Test run with|error:|✘" || true
grep -q "Test run with .* passed" "$work/ill.log"
echo "== Swift-Stickers $(git -C "$stickers" rev-parse --short HEAD), Clients/DocumentMediaClient"
mkdir -p "$work/stk/Clients"
for entry in "$stickers"/*; do [ "$(basename "$entry")" = Clients ] || ln -sfn "$entry" "$work/stk/"; done
redirect "$stickers/Clients/DocumentMediaClient" "$work/stk/Clients/DocumentMediaClient"
swift run --package-path "$work/stk/Clients/DocumentMediaClient" --scratch-path "$work/s-stk" 2>&1 | tee "$work/stk.log" \
  | grep -E "^(PASS|FAIL)|error:" || true
! grep -q "^FAIL" "$work/stk.log" && grep -q "^PASS" "$work/stk.log"
