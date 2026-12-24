#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes a theme as the styles of a Word document and an OpenDocument text with a sample, turns both and the same
# sample in HTML into PDF and checks text, fonts, colors and distances.
#
#   Scripts/check-office-theme.sh <out-dir>
#
# Needs: swift, LibreOffice Writer, node with playwright and Chromium, pdftotext, pdffonts and pdftoppm
# (poppler-utils), python3 with Pillow, and the fonts DejaVu Sans, Liberation Serif and Liberation Mono.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"

swift run -q --package-path "$root/Clients/15-OfficeTheme" office-theme "$out"

for case in light dark; do
  for target in docx odt html; do
    (
      cd "$out/$case/$target" && rm -f page-*.png main.pdf
      if [ "$target" = html ]; then
        node "$root/Scripts/print-chromium.js" main.html main.pdf
      else
        python3 "$root/Scripts/pack-document.py" . "main.$target"
        soffice "-env:UserInstallation=file://$out/libreoffice" --headless --convert-to pdf "main.$target" > run.txt 2>&1
      fi
      pdftotext -layout main.pdf main.txt && pdftotext -bbox main.pdf words.html
      pdffonts main.pdf > fonts.txt && pdftoppm -r 100 -png main.pdf page
    )
  done
done
python3 "$root/Scripts/check-office-theme.py" "$out"
