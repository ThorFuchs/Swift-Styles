#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds the Petrol client, writes every step, renders it with Typst and Chromium and compares
# what was requested, resolved and actually loaded.
#
#   Scripts/render-petrol.sh <out-dir> <Swift-Fonts checkout at the bound revision>
#
# Needs: swift, typst (0.13 or newer), pdffonts (poppler-utils), node with playwright.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"
fonts="$(cd "$2" && pwd)"
typst="${TYPST:-typst}"

swift run -q --package-path "$root/Clients/5-Petrol" petrol-styles "$root/Examples/Petrol" "$out" --font-root "$fonts"

: > "$out/loaded-typst.txt"
for step in 0-original 1-edited 2-tile 3-surface; do
  for mode in light dark; do
    (cd "$out/$step" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts "sample-$mode.typ" "sample-$mode.pdf" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts --ppi 144 "sample-$mode.typ" "sample-$mode.png" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts "sample-$mode.typ" "sample-$mode.svg")
    echo "== $step/$mode" >> "$out/loaded-typst.txt"
    pdffonts "$out/$step/sample-$mode.pdf" >> "$out/loaded-typst.txt"
  done
done
"$typst" --version > "$out/typst-version.txt"

node "$root/Scripts/check-html.mjs" "$out"
python3 "$root/Scripts/compare-petrol.py" "$out"
