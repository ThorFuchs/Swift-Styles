#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares a fresh resolution (Package.resolved, written by `swift package resolve`) with the
# pins this snapshot is qualified with, and lists what was fetched. The repository tracks no
# lockfile, so the expected pins live here.
#   check-graph.py <package-root> default|fontresolution [<scratch-path>]
# A fresh default-trait resolution fetches only Swift-Color; FontResolution adds Typography
# and Fonts (and their dependencies).
import json, sys
from pathlib import Path

expected = {
    "swift-color": {"version": "0.1.1", "revision": "ecd39842dc2a859a720fcafe2ed3c910b4c0d585"},
    "swift-typography": {"version": "0.2.0", "revision": "1d913ef0ea2123e236057d2e08ba4be3a69e31db"},
    "swift-fonts": {"version": "0.3.0", "revision": "f68485ffdbfa18bd59a9cded4bae3dccc443b748"},
}
root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
mode = sys.argv[2] if len(sys.argv) > 2 else "default"
scratch = Path(sys.argv[3]) if len(sys.argv) > 3 else root / ".build"
if mode == "default":
    expected = {"swift-color": expected["swift-color"]}
    forbidden = {"swift-typography", "swift-fonts"}
else:
    forbidden = set()
state_file = scratch / "workspace-state.json"
if mode != "default" and state_file.exists():
    # A build with its own scratch path records its checkouts here, not in Package.resolved.
    pins = {d["packageRef"]["identity"]: d["state"]["checkoutState"]
            for d in json.loads(state_file.read_text())["object"]["dependencies"] if "checkoutState" in d["state"]}
else:
    pins = {p["identity"]: p["state"] for p in json.loads((root / "Package.resolved").read_text())["pins"]}
failed = False
for identity, state in sorted(pins.items()):
    want = expected.get(identity)
    ok = want is None or all(state.get(k) == v for k, v in want.items())
    failed |= not ok
    print(f"{'ok  ' if ok else 'DIFF'} {identity} {state.get('version', '-')} {state['revision'][:9]}"
          + ("" if ok else f" (expected {want})"))
for identity in sorted(set(expected) - set(pins)):
    failed = True
    print(f"MISS {identity}")
for identity in sorted(forbidden & set(pins)):
    failed = True
    print(f"EXTRA {identity} is resolved without FontResolution")
checkouts = sorted(p.name for p in (scratch / "checkouts").iterdir()) if (scratch / "checkouts").exists() else []
print("fetched:", ", ".join(checkouts))
sys.exit(1 if failed else 0)
