#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares the three stages per step and mode:
#   requested  the protocol's font request and role values (from the style project)
#   resolved   the bound face (provider revision, face, index, SHA-256)
#   loaded     what Chromium reports for the page and what Typst embedded in the PDF
# Exits non-zero on any difference.
import hashlib, json, re, subprocess, sys
from pathlib import Path
from PIL import Image

out = Path(sys.argv[1])
chromium = json.loads((out / "loaded-chromium.json").read_text())
typst = (out / "loaded-typst.txt").read_text()
failures, lines = [], []

def check(name, ok, detail=""):
    lines.append(f"{'PASS' if ok else 'FAIL'} {name}{' — ' + detail if detail else ''}")
    if not ok:
        failures.append(name)

def rgb(hex_):
    return "rgb({}, {}, {})".format(*(int(hex_[i:i + 2], 16) for i in (1, 3, 5)))

def contrast(a, b):
    def lum(h):
        c = [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
        c = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    x, y = lum(a), lum(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)

def hex_of(rgb_text):
    return "#" + "".join(f"{int(v):02X}" for v in re.findall(r"\d+", rgb_text)[:3])

def swatch(path, period):
    """Pixel facts of a tile swatch: largest difference to the pixel one cell over (0 = exact
    repeat), largest step between neighbours across a cell edge and inside a cell, and the
    closest pixel to each color."""
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    def diff(a, b):
        return max(abs(x - y) for x, y in zip(a, b))
    repeat = max([diff(px[x, y], px[x + period, y]) for x in range(w - period) for y in range(h)]
                 + [diff(px[x, y], px[x, y + period]) for x in range(w) for y in range(h - period)] or [0])
    inner = edge = 0
    for y in range(h):
        for x in range(w):
            for dx, dy in ((1, 0), (0, 1)):
                if x + dx < w and y + dy < h:
                    d = diff(px[x, y], px[x + dx, y + dy])
                    if ((x + dx) % period == 0 and dx) or ((y + dy) % period == 0 and dy):
                        edge = max(edge, d)
                    else:
                        inner = max(inner, d)
    pixels = list(getattr(im, "get_flattened_data", im.getdata)())
    def nearest(hex_):
        c = tuple(int(hex_[i:i + 2], 16) for i in (1, 3, 5))
        return min(diff(p, c) for p in set(pixels))
    return repeat, edge, inner, nearest

for step in ["0-original", "1-edited", "2-tile", "3-surface"]:
    protocol = json.loads((out / step / "protocol.json").read_text())
    css = {m: (out / step / f"{m}.css").read_text() for m in ["light", "dark"]}
    style_typ = (out / step / "style.typ").read_text().lower()
    for mode in ["light", "dark"]:
        record = protocol["modes"][mode]
        page = chromium[f"{step}/{mode}"]
        roles = {r["role"]: r["values"] for r in record["roles"]}
        uses = {f["use"]: f for f in record["fonts"]}
        # Requested and resolved: every text role is bound exactly, by digest.
        inexact = [u for u, f in uses.items() if f["verified"]["state"] != "exact" or f["verified"]["sha256"] != f["bound"]["sha256"]]
        check(f"{step}/{mode} every text role resolved exactly", not inexact, ", ".join(inexact) or f"{len(uses)} uses")
        bound = {f["bound"]["file"]: f["bound"]["sha256"] for f in uses.values()}
        served = all(hashlib.sha256((out / "fonts" / Path(file).name).read_bytes()).hexdigest() == sha for file, sha in bound.items())
        check(f"{step}/{mode} served font files match their bindings", served, f"{len(bound)} files")
        # Loaded: the face Chromium actually drew each element with.
        expected = {"paragraph": uses["paragraph"], "strong": uses["strong"], "emphasis": uses["emphasis"],
                    "headerCell": uses["table.header-cell"], "heading1": uses["heading.1"]}
        for name, use in expected.items():
            want = "SourceSans3-" + ("Bold" if use["requested"]["weight"] == 700 else "It" if use["requested"]["italic"] else "Regular")
            glyphs = {f["postScriptName"]: f["glyphs"] for f in page["platformFonts"][name]}
            if name == "paragraph":
                # The first paragraph holds the emphasis span; its own text is what remains.
                for f in page["platformFonts"]["emphasis"]:
                    glyphs[f["postScriptName"]] = glyphs.get(f["postScriptName"], 0) - f["glyphs"]
            got = [ps for ps, n in glyphs.items() if n > 0]
            check(f"{step}/{mode} chromium drew {name} with {want}", got == [want], ", ".join(got))
        check(f"{step}/{mode} body size", page["body"]["fontSizePx"] == roles["body"]["size"]["px"], f"{page['body']['fontSizePx']} px")
        check(f"{step}/{mode} heading.1 size", page["h1"]["fontSizePx"] == roles["heading.1"]["size"]["px"], f"{page['h1']['fontSizePx']} px")
        check(f"{step}/{mode} paragraph space", page["body"]["marginBottomPx"] == roles["paragraph"]["spaceAfter"]["px"],
              f"{page['body']['marginBottomPx']} px")
        check(f"{step}/{mode} ink", page["body"]["color"] == rgb(roles["body"]["foreground"]))
        check(f"{step}/{mode} paper", page["paper"] == rgb(record["paper"]))
        paint = record["paints"][0]
        # An axis-aligned tile repeats one cell; a rotated one is a single SVG over the whole row.
        rotated = paint["placement"]["rotationDegrees"] % 360 != 0
        cell = f"{paint['cell']['px']:g}px {paint['cell']['px']:g}px"
        check(f"{step}/{mode} header tile drawn", page["headerRow"]["backgroundImage"].startswith('url("data:image/svg+xml')
              and page["headerRow"]["backgroundSize"] == ("100% 100%" if rotated else cell),
              f"{paint['pattern']} {paint['key']}" + (f" rotated {paint['placement']['rotationDegrees']:g}°" if rotated else ""))
        # Typst draws the tile, or the fallback color where the profile allows it.
        typst_target = paint["targets"]["typst"]
        check(f"{step}/{mode} typst header as the protocol says", typst_target == ("fallback" if rotated else "tile")
              and (("header-row: tiling" in style_typ) == (typst_target == "tile")), typst_target)
        # The tile itself on a 36 pt / 48 px swatch, as Typst rasterizes it, as its PDF and SVG, and as
        # Chromium draws the CSS: it repeats exactly, shows no seam at the cell edges and uses the channel colors.
        # The small dot of dots.fine is antialiased, so its color is matched within 32 of 255.
        renders = [("css", 2 * paint["cell"]["px"])]
        if typst_target == "tile":
            renders = [("typst", 2 * paint["cell"]["pt"]), ("pdf", 2 * paint["cell"]["pt"]), ("svg", 2 * paint["cell"]["px"])] + renders
        for kind, period in renders:
            repeat, edge, inner, nearest = swatch(out / step / f"swatch-{mode}-{kind}.png", int(round(period)))
            far = {name: nearest(c["color"]) for name, c in paint["channels"].items()}
            if rotated and kind == "css":
                check(f"{step}/{mode} css rotated swatch draws every channel", all(v <= 32 for v in far.values()),
                      ", ".join(f"{k} {v}" for k, v in sorted(far.items())))
                continue
            check(f"{step}/{mode} {kind} swatch repeats without seams",
                  repeat <= 2 and edge <= inner and all(v <= 32 for v in far.values()),
                  f"repeat {repeat}, edge step {edge} ≤ inner {inner}, channels " + ", ".join(f"{k} {v}" for k, v in sorted(far.items())))
        # Header contrast, from the text color Chromium computed and the channel colors both targets draw.
        text = hex_of(page["headerCellColor"])
        channels = {name: c["color"].upper() for name, c in paint["channels"].items()}
        in_css = all(f"%23{c[1:].lower()}" in css[mode].lower() or f"%23{c[1:]}" in css[mode] for c in channels.values())
        in_typst = typst_target != "tile" or all(c.lower() in style_typ for c in channels.values())
        worst = min(contrast(text, c) for c in channels.values())
        check(f"{step}/{mode} header text contrast ≥ 4.5:1 on every channel", worst >= 4.5 and in_css and in_typst,
              f"{text} lowest {worst:.2f}:1, channels {', '.join(f'{k} {v}' for k, v in sorted(channels.items()))}")
        # Laid out by Typst: the extra space between the two paragraphs, beyond the line pitch, is the margin.
        layout = subprocess.run(["pdftotext", "-bbox-layout", str(out / step / f"sample-{mode}.pdf"), "-"],
                                capture_output=True, text=True, check=True).stdout
        blocks = [[float(y) for y in re.findall(r'<line xMin="[^"]*" yMin="([^"]*)"', b)]
                  for b in layout.split("<block")[1:]]
        first, second = blocks[1], blocks[2]  # heading, then the two sample paragraphs
        extra = (second[0] - first[-1]) - (first[1] - first[0])
        want = roles["paragraph"]["spaceAfter"]["px"] * 0.75
        check(f"{step}/{mode} typst paragraph space", abs(extra - want) < 0.05, f"{extra:.2f} pt beyond the line pitch, want {want:g} pt")
        # Table rules as drawn: one line below each row, none vertical, in the protocol's width and color.
        rule = record["tableRule"]
        # Chromium snaps a border below one device pixel up to one pixel (0.5 pt is 0.667 CSS px).
        rule_px = float(rule["width"].rstrip("pt")) / 0.75
        drawn_px = max(1, int(rule_px))
        borders = page["tableBorders"]
        want_cell = ["none", "none", f"{drawn_px}px solid {rgb(rule['color'])}", "none"]
        bad = [b for b in borders if b != want_cell]
        check(f"{step}/{mode} chromium table rules below each row only", len(borders) == 9 and not bad,
              f"{len(borders)} cells, {borders[0][2]} for {rule['width']}" + (f", differs: {bad[0]}" if bad else ""))
        svg = (out / step / f"sample-{mode}.svg").read_text()
        strokes = re.findall(r'<path fill="none" stroke="([^"]+)" stroke-width="([^"]+)"[^>]*d="M 0 0([vh])', svg)
        vertical = [s for s in strokes if s[2] == "v"]
        horizontal = [s for s in strokes if s[2] == "h"]
        width = float(rule["width"].rstrip("pt"))
        check(f"{step}/{mode} typst table rules below each row only",
              not vertical and len(horizontal) == 3 and all(c.upper() == rule["color"] and float(w) == width for c, w, _ in horizontal),
              f"{len(horizontal)} horizontal, {len(vertical)} vertical, {sorted({c.upper() for c, _, _ in strokes})}")
        # Loaded in Typst: only bound faces, and the ones the sample uses.
        section = typst.split(f"== {step}/{mode}\n")[1].split("==")[0]
        embedded = sorted({re.sub(r"^[A-Z]{6}\+", "", l.split()[0]).replace("-Identity-H", "") for l in section.splitlines()[2:] if l.strip()})
        check(f"{step}/{mode} typst embedded exactly Regular, Bold and Italic",
              embedded == ["SourceSans3-Bold", "SourceSans3-It", "SourceSans3-Regular"],
              ", ".join(embedded))

print("\n".join(lines))
(out / "compare.txt").write_text("\n".join(lines) + "\n")
sys.exit(1 if failures else 0)
