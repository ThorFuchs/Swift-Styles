#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Checks the PDF files of check-office-theme.sh: check-office-theme.py <out-dir>"""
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
    "paper": ("#FBFAF7", "#101818"), "accent": ("#0B5C63", "#6CC5CC"), "marker": ("#A03010", "#FFB090"),
    "quote": ("#D5E8E6", "#18403F"), "code": ("#E9E4D8", "#33302A"), "alert": ("#F6E3C5", "#453414"),
    "keyword": ("#A00060", "#FF90D0"), "title": ("#5030A0", "#C0B0FF"),
}


def places(folder):
    """The page, left and top of each word where it stands first, in points."""
    result = {}
    for page, part in enumerate((folder / "words.html").read_text().split("<page ")[1:]):
        for x, y, word in re.findall(r'<word xMin="([\d.]+)" yMin="([\d.]+)"[^>]*>([^<]*)</word>', part):
            # An entry of the contents ends with dots and its page.
            result.setdefault(re.sub(r"\.{3,}\d*$", "", word), (page, float(x), float(y)))
    return result


# Pairs of neighbors on one page, whose distance is the theme's and not a browser's default.
# Lines of one size only: an office program puts the rest of a line's height above the text, a browser on both sides.
NEIGHBORS = [("chapter-one", "section-one"), ("section-one", "section-two"),
             ("section-two", "part-one"), ("part-one", "chapter-two"),
             ("First", "Second"), ("Note", "Tip"), ("inner-one", "inner-two"), ("bullet-one", "bullet-two"),
             ("bullet-two", "inner-one"), ("row-1", "row-2"), ("bullet-three", "entry-1"), ("entry-9", "entry-10")]

for case in ("light", "dark"):
    dark = case == "dark"
    page = places(out / case / "html")
    for target in ("docx", "odt"):
        folder = out / case / target
        text = (folder / "main.txt").read_text()
        words = " ".join(text.split())
        name = f"{case} {target}"
        missing = [w for w in (
            [f"Level {n}" for n in range(2, 7)] + [f"code {n} {{ }} // remark" for n in range(1, 5)]
            + [f"row-{n} {n}" for n in range(1, 5)] + ["Sample-title Sample-subtitle Sample-byline Contents-title chapter-one"] + ["First quoted words.", "Second quoted words.", "Alert text."]
            + ["Note", "Tip", "Important", "Warning", "Caution", "☒ Done", "☐ Open", "Picture", "Caption", "Last words."])
            if w not in words]
        check(f"{name}: all text", not missing, missing)
        check(f"{name}: roman numbers", re.search(r"\bviii\.\s+entry-8", text) is not None)
        check(f"{name}: square bullets", len(re.findall(r"▪\s+(?:bullet|inner)-", text)) == 5)

        fonts = (folder / "fonts.txt").read_text()
        for font in ("DejaVuSans", "DejaVuSans-Bold", "LiberationSerif-Bold", "LiberationMono", "LiberationMono-Bold", "LiberationMono-Italic"):
            check(f"{name}: {font}", re.search(rf"\+{font}\s", fonts) is not None, fonts)
        # Word turns bold off where a bold word stands in a bold heading, unless it is told otherwise.
        check(f"{name}: strong words in a heading stay bold", not re.search(r"\+LiberationSerif\s", fonts), fonts)

        images = [Image.open(p).convert("RGB") for p in sorted(folder.glob("page-*.png"))]
        check(f"{name}: paper on every page", all(i.getpixel((3, 3)) == rgb(COLORS["paper"][dark]) for i in images),
              [i.getpixel((3, 3)) for i in images])
        pages = [dict((c, n) for n, c in i.getcolors(1 << 24)) for i in images]
        for color in ("accent", "marker", "quote", "code", "alert", "keyword", "title"):
            count = sum(p.get(rgb(COLORS[color][dark]), 0) for p in pages)
            other = sum(p.get(rgb(COLORS[color][not dark]), 0) for p in pages)
            check(f"{name}: color {color}", count > (15 if color == "keyword" else 50) and other < 50, (count, other))

        found = places(folder)
        for a, b in NEIGHBORS:
            if found[a][0] != found[b][0] or page[a][0] != page[b][0]:
                check(f"{name}: {a} and {b} on one page", False, (found[a], found[b], page[a], page[b]))
                continue
            want = (page[b][1] - page[a][1], page[b][2] - page[a][2])
            have = (found[b][1] - found[a][1], found[b][2] - found[a][2])
            check(f"{name}: {a} to {b} as in CSS", all(abs(x - y) < 1.5 for x, y in zip(want, have)), (want, have))

print(f"{failures} failures")
sys.exit(1 if failures else 0)
