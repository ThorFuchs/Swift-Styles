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
    # A tile swatch, 36 pt square, from the same paints style.typ uses: raster, PDF and SVG.
    cat > "$out/$step/swatch-$mode.typ" <<TYP
#import "style.typ": paints
#set page(width: auto, height: auto, margin: 0pt)
#let tile = paints.at("$mode").at("header-row", default: none)
#rect(width: 36pt, height: 36pt, stroke: none, fill: if tile == none { white } else { tile })
TYP
    (cd "$out/$step" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts --ppi 144 "swatch-$mode.typ" "swatch-$mode-typst.png" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts "swatch-$mode.typ" "swatch-$mode.pdf" &&
      "$typst" compile --ignore-system-fonts --font-path ../fonts "swatch-$mode.typ" "swatch-$mode.svg" &&
      pdftoppm -r 144 -png -singlefile "swatch-$mode.pdf" "swatch-$mode-pdf")
    echo "== $step/$mode" >> "$out/loaded-typst.txt"
    pdffonts "$out/$step/sample-$mode.pdf" >> "$out/loaded-typst.txt"
  done
done
"$typst" --version > "$out/typst-version.txt"

node "$root/Scripts/check-html.mjs" "$out"
python3 "$root/Scripts/compare-petrol.py" "$out"
