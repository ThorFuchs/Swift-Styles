#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares Core Text's native layout (native-<mode>.json, written by the Petrol client on Apple
# platforms) with the protocol: the face drawn per run, its file, the size in layout points
# (16 CSS px = 16 pt), the ink, the line pitch and the paragraph space. Exits non-zero on any difference.
import json, sys
from pathlib import Path

out = Path(sys.argv[1])
failures, lines = [], []

def check(name, ok, detail=""):
    lines.append(f"{'PASS' if ok else 'FAIL'} {name}" + (f" — {detail}" if detail else ""))
    if not ok:
        failures.append(name)

faces = {"heading.1": "SourceSans3-Regular", "paragraph": "SourceSans3-Regular", "strong": "SourceSans3-Bold",
         "emphasis": "SourceSans3-It"}
pages = 0
for step in ["0-original", "1-edited", "2-tile", "3-surface"]:
    protocol = json.loads((out / step / "protocol.json").read_text())
    for mode in ["light", "dark"]:
        native_file = out / step / f"native-{mode}.json"
        if not native_file.exists():
            continue
        pages += 1
        native = json.loads(native_file.read_text())
        record = protocol["modes"][mode]
        roles = {r["role"]: r["values"] for r in record["roles"]}
        runs = native["runs"]
        wrong = [f"{r['role']}:{r['postScriptName']}/{r['file']}" for r in runs
                 if r["postScriptName"] != faces.get(r["role"]) or r["file"] != faces.get(r["role"], "") + ".otf"]
        # Every role of the sample must have been drawn: a missing run is a failure, not a pass.
        drawn = {r["role"] for r in runs}
        check(f"{step}/{mode} core text drew every role of the sample", drawn == set(faces), ", ".join(sorted(drawn)))
        check(f"{step}/{mode} core text drew each role with its bound file", runs and not wrong,
              ", ".join(sorted({f"{r['role']} {r['postScriptName']}" for r in runs})) + (f"; wrong {wrong}" if wrong else ""))
        sizes = {r["role"]: r["pointSize"] for r in runs}
        check(f"{step}/{mode} sizes in layout points equal CSS px",
              sizes.get("heading.1") == roles["heading.1"]["size"]["px"] and sizes.get("paragraph") == roles["body"]["size"]["px"],
              f"heading.1 {sizes.get('heading.1')} pt, paragraph {sizes.get('paragraph')} pt")
        ink = roles["body"]["foreground"]
        check(f"{step}/{mode} ink", all(r["color"] == ink for r in runs), ink)
        check(f"{step}/{mode} paper", native["paper"] == record["paper"], native["paper"])
        paragraphs = [b["baselines"] for b in native["blocks"] if b["role"] == "paragraph"]
        size = roles["body"]["size"]["px"]
        pitch = paragraphs[0][1] - paragraphs[0][0]
        want_pitch = size * roles["body"]["lineHeight"]
        extra = (paragraphs[1][0] - paragraphs[0][-1]) - pitch
        want = roles["paragraph"]["spaceAfter"]["px"]
        check(f"{step}/{mode} line pitch", abs(pitch - want_pitch) < 0.01, f"{pitch:g} pt, want {want_pitch:g}")
        check(f"{step}/{mode} paragraph space", abs(extra - want) < 0.01, f"{extra:g} pt beyond the pitch, want {want:g}")
        check(f"{step}/{mode} gaps reported", native["notDrawn"] == ["table", "tile surfaces"], ", ".join(native["notDrawn"]))

check("native pages written", pages == 8, f"{pages} pages")
print("\n".join(lines))
(out / "native-compare.txt").write_text("\n".join(lines) + "\n")
sys.exit(1 if failures else 0)
