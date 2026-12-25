#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Checks the PDF files of check-latex-theme.sh: check-latex-theme.py <out-dir>"""
import pathlib
import re
import sys

from PIL import Image

out = pathlib.Path(sys.argv[1])
failures = 0


def check(name, ok, found=""):
    global failures
    failures += not ok
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {found}"))


def rgb(value):
    return tuple(int(value[i:i + 2], 16) for i in (1, 3, 5))


# The colors of the client's theme: light, dark.
COLORS = {
    "paper": ("#FBFAF7", "#101818"), "accent": ("#0B5C63", "#6CC5CC"),
    "quote": ("#D5E8E6", "#18403F"), "code": ("#E9E4D8", "#33302A"),
    "keyword": ("#A00060", "#FF90D0"), "title": ("#5030A0", "#C0B0FF"),
}

for case in ("light", "dark", "chapter"):
    folder = out / case
    text = (folder / "main.txt").read_text()
    words = " ".join(text.split())
    log = (folder / "main.log").read_text(errors="replace")

    missing = [w for w in (
        [f"Quote {n}" for n in range(1, 31)] + [f"code {n} {{ \\x % # }}" for n in range(1, 61)]
        + [f"function name{n} = {{ // remark\\{n} }}" for n in range(1, 10)] + [f"Entry {n}" for n in range(1, 31)] + ["Sample title in words Sample subtitle Ada Example, Bo Sample · 25 December Contents", "Inner", "Done", "Open", "Alert text.", "Caption image"]
        + [f"Kind {k}" for k in ("note", "tip", "important", "warning", "caution")]
        + [f"Figure {'1.1' if case == 'chapter' else 1}: Caption figure", "Last words.", "Note below."]) if w not in words]
    check(f"{case}: all text", not missing, missing)
    rows = [n for n in range(1, 51) if not re.search(rf"Row {n}\s+{n}\b", text)]
    check(f"{case}: all rows of the table", not rows, rows)
    check(f"{case}: the header row repeats", len(re.findall(r"Name\s+Number", text)) >= 2)
    check(f"{case}: roman numbers", re.search(r"\bxxx\.\s+Entry 30", text) is not None)
    check(f"{case}: level 6 in the document", "Level six" in words)

    fonts = (folder / "fonts.txt").read_text()
    for font in ("DejaVuSans", "LiberationSerif", "LiberationMono"):
        check(f"{case}: {font}", font in fonts, fonts)
    check(f"{case}: the missing font has a warning", "The font No Such Font" in log)
    check(f"{case}: no text beyond the margin", not re.search(r"Overfull \\hbox \((\d{2,})", log),
          re.findall(r"Overfull .*", log))

    images = [Image.open(p).convert("RGB") for p in sorted(folder.glob("page-*.png"))]
    dark = case == "dark"
    check(f"{case}: paper on every page",
          all(i.getpixel((3, 3)) == rgb(COLORS["paper"][dark]) for i in images), [i.getpixel((3, 3)) for i in images])
    for name in ("accent", "quote", "code", "keyword", "title"):
        want = rgb(COLORS[name][dark])
        other = rgb(COLORS[name][not dark])
        pages = [dict((c, n) for n, c in i.getcolors(1 << 20)) for i in images]
        count = sum(p.get(want, 0) for p in pages)
        check(f"{case}: color {name}", count > (15 if name == "keyword" else 50) and not any(p.get(other, 0) > 50 for p in pages), count)
        if name in ("quote", "code"):
            check(f"{case}: {name} runs over a page break", sum(p.get(want, 0) > 500 for p in pages) >= 2)

print(f"{failures} failures")
sys.exit(1 if failures else 0)
