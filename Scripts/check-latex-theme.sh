#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes a theme as a LaTeX package with a sample document, turns it into PDF and checks text, fonts and colors.
#
#   Scripts/check-latex-theme.sh <out-dir>
#
# Needs: swift, lualatex (TeX Live 2023 with the packages in Docs/LaTeXElements.md), pdftotext, pdffonts and
# pdftoppm (poppler-utils), python3 with Pillow, and the fonts DejaVu Sans, Liberation Serif and Liberation Mono.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"

swift run -q --package-path "$root/Clients/14-LaTeXTheme" latex-theme "$out"

for case in light dark chapter; do
  (
    cd "$out/$case" && rm -f page-*.png
    # Twice, for the contents and the widths of the table.
    for _ in 1 2; do
      lualatex -interaction=nonstopmode -halt-on-error main.tex > run.txt || { grep -A8 '^!' run.txt; exit 1; }
    done
    pdftotext -layout main.pdf main.txt && pdffonts main.pdf > fonts.txt && pdftoppm -r 50 -png main.pdf page
  )
done
python3 "$root/Scripts/check-latex-theme.py" "$out"
