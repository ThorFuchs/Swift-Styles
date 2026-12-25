#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Exports a style in every format, starts a new document from each Word and OpenDocument template in LibreOffice,
# types with the styles from the menu and checks fonts, colors, pages and lists. If typst and lualatex are
# installed, their templates are compiled too.
#
#   Scripts/check-templates.sh <out-dir>
#
# Needs: swift, LibreOffice Writer with python3-uno, pdftotext (poppler-utils), and the fonts DejaVu Sans,
# Liberation Serif and Liberation Mono.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"

swift run -q --package-path "$root/Clients/16-Templates" style-templates "$out"

for case in light dark book plain; do
  python3 "$root/Scripts/pack-document.py" "$out/$case/word" ../template.dotx
  python3 "$root/Scripts/pack-document.py" "$out/$case/openDocument" ../template.ott
  if command -v typst > /dev/null; then
    typst compile "$out/$case/typst/template.typ" "$out/$case/typst.pdf"
  fi
  if command -v lualatex > /dev/null; then
    (cd "$out/$case/latex" && lualatex -interaction=nonstopmode -halt-on-error template.tex > run.txt)
  fi
done
"${UNO_PYTHON:-/usr/bin/python3}" "$root/Scripts/check-templates.py" "$out"
