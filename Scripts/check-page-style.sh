#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes the page style samples for every target, turns them into PDF and measures the pages.
#
#   Scripts/check-page-style.sh <out-dir> [typst latex weasyprint chromium docx odt]
#
# Needs: swift, pdftotext and pdftoppm (poppler-utils), python3 with Pillow, and for each target
#   typst       typst (0.15)
#   latex       lualatex with fontspec, geometry, xcolor, graphicx and multicol (TeX Live 2023)
#   weasyprint  weasyprint (70)
#   chromium    node with playwright
#   docx, odt   LibreOffice Writer (24.2)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"
shift
[ $# -gt 0 ] || set -- typst latex weasyprint chromium docx odt

swift run -q --package-path "$root/Clients/11-PageStyle" page-style "$out"

compile() {
  case "$1" in
    typst) "${TYPST:-typst}" compile --ignore-system-fonts main.typ main.pdf ;;
    latex)
      # Twice, because the first run doesn't know the last page number.
      for _ in 1 2; do
        lualatex -interaction=nonstopmode -halt-on-error main.tex > run.txt || { grep -A8 '^!' run.txt; return 1; }
      done ;;
    weasyprint) weasyprint -q main.html main.pdf ;;
    chromium) node "$root/Scripts/print-chromium.js" main.html main.pdf ;;
    docx | odt)
      python3 "$root/Scripts/pack-document.py" . "main.$1"
      soffice "-env:UserInstallation=file://$out/libreoffice" --headless \
        --convert-to 'pdf:writer_pdf_Export:{"IsSkipEmptyPages":{"type":"boolean","value":"false"}}' "main.$1" > run.txt 2>&1 ;;
    *) echo "unknown target $1" >&2; return 1 ;;
  esac
}

status=0
for target in "$@"; do
  for case in book draft a4 letter print sections; do
    (cd "$out/$target/$case" && rm -f page-*.png && compile "$target" &&
      pdftotext -bbox main.pdf main.html.txt && pdftoppm -r 36 -png main.pdf page)
  done
  python3 "$root/Scripts/check-page-style.py" "$out" "$target" || status=1
done
exit $status
