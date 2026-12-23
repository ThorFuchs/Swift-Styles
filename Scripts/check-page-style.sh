#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes the page style samples, compiles them with Typst and measures the pages.
#
#   Scripts/check-page-style.sh <out-dir>
#
# Needs: swift, typst (0.15), pdftotext and pdftoppm (poppler-utils), python3 with Pillow.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"
typst="${TYPST:-typst}"

swift run -q --package-path "$root/Clients/11-PageStyle" page-style "$out"
for case in book draft a4 letter; do
  (cd "$out/$case" &&
    "$typst" compile --ignore-system-fonts main.typ main.pdf &&
    pdftotext -bbox main.pdf main.html &&
    pdftoppm -r 36 -png main.pdf page)
done
python3 "$root/Scripts/check-page-style.py" "$out"
