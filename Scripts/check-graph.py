#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares a fresh resolution (Package.resolved, written by `swift package resolve`) with the
# pins this snapshot is qualified with, and lists what was fetched and, separately, what was compiled.
# The pins are the tag commits of the qualified releases; any other version or revision fails. The repository tracks no
# lockfile, so the expected pins live here.
#   check-graph.py <package-root> default|fontresolution [<scratch-path>]
# A fresh default-trait resolution fetches only Swift-Color and Swift-ZIP; FontResolution adds Typography
# and Fonts (and their dependencies).
import json, sys
from pathlib import Path

expected = {
    "swift-color": {"version": "0.2.1", "revision": "26a8b4b977ea5c5a768b98e26040a2d2899320a0"},
    "swift-typography": {"version": "0.3.2", "revision": "6cbd07b10dfc54947667e88af9c3c2f0facc101c"},
    "swift-fonts": {"version": "0.3.2", "revision": "19dc14b93419043665e6b292ee67cfdf7ccf128b"},
    "swift-zip": {"version": "0.1.0", "revision": "e0f94f5815800fbe7d2c08f11c396833b0218117"},
}
root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
mode = sys.argv[2] if len(sys.argv) > 2 else "default"
scratch = Path(sys.argv[3]) if len(sys.argv) > 3 else root / ".build"
if mode == "default":
    expected = {name: expected[name] for name in ("swift-color", "swift-zip")}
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
# What was compiled is a separate fact from what was fetched: a fetched package may contribute no module.
compiled = {}
for target in (scratch / "out" / "Intermediates.noindex").glob("*.build/*/*-t.build"):
    package = target.parent.parent.name.removesuffix(".build")
    compiled.setdefault(package, set()).add(target.name.removesuffix("-t.build"))
for target in scratch.glob("*/debug/*.build"):  # the older native build layout has no package level
    compiled.setdefault("(modules)", set()).add(target.name.removesuffix(".build"))
for package in sorted(compiled):
    print(f"compiled: {package}: {', '.join(sorted(compiled[package]))}")
if not compiled:
    print("compiled: (nothing built in this scratch path yet)")
sys.exit(1 if failed else 0)
