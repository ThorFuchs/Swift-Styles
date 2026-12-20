#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares the three stages per step and mode:
#   requested  the protocol's font request and role values (from the style project)
#   resolved   the bound face (provider revision, face, index, SHA-256)
#   loaded     what Chromium reports for the page and what Typst embedded in the PDF
# Exits non-zero on any difference.
import hashlib, json, re, sys
from pathlib import Path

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

for step in ["0-original", "1-edited", "2-tile"]:
    protocol = json.loads((out / step / "protocol.json").read_text())
    for mode in ["light", "dark"]:
        record = protocol["modes"][mode]
        page = chromium[f"{step}/{mode}"]
        roles = {r["role"]: r["values"] for r in record["roles"]}
        for font in record["fonts"]:
            bound, verified = font["bound"], font["verified"]
            check(f"{step}/{mode} {font['use']} resolved exactly", verified["state"] == "exact"
                  and verified["sha256"] == bound["sha256"], bound["faceID"])
        sha = record["fonts"][0]["bound"]["sha256"]
        file = out / "fonts" / Path(record["fonts"][0]["bound"]["file"]).name
        check(f"{step}/{mode} served font file matches binding", hashlib.sha256(file.read_bytes()).hexdigest() == sha)
        loaded = [f for f in page["faces"] if f["family"] == "Source Sans 3" and f["status"] == "loaded"]
        check(f"{step}/{mode} chromium loaded Source Sans 3", bool(loaded) and page["sourceSansRendered"])
        check(f"{step}/{mode} body size", page["body"]["fontSizePx"] == roles["body"]["size"]["px"],
              f"{page['body']['fontSizePx']} px")
        check(f"{step}/{mode} heading.1 size", page["h1"]["fontSizePx"] == roles["heading.1"]["size"]["px"],
              f"{page['h1']['fontSizePx']} px")
        check(f"{step}/{mode} paragraph space", page["body"]["marginBottomPx"] == roles["paragraph"]["spaceAfter"]["px"],
              f"{page['body']['marginBottomPx']} px")
        check(f"{step}/{mode} ink", page["body"]["color"] == rgb(roles["body"]["foreground"]))
        check(f"{step}/{mode} paper", page["paper"] == rgb(record["paper"]))
        paint = record["paints"][0]
        check(f"{step}/{mode} header tile drawn", page["headerRow"]["backgroundImage"].startswith('url("data:image/svg+xml')
              and page["headerRow"]["backgroundSize"] == f"{paint['cell']['px']:g}px {paint['cell']['px']:g}px",
              f"{paint['pattern']} {paint['key']}")
        section = typst.split(f"== {step}/{mode}\n")[1].split("==")[0]
        check(f"{step}/{mode} typst embedded SourceSans3-Regular", re.search(r"\+SourceSans3-Regular", section) is not None)
        others = [l.split()[0] for l in section.splitlines()[2:] if l.strip() and "SourceSans3-Regular" not in l]
        check(f"{step}/{mode} typst embedded no other face", not others, ", ".join(others))

print("\n".join(lines))
(out / "compare.txt").write_text("\n".join(lines) + "\n")
sys.exit(1 if failures else 0)
