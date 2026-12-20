#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares a fresh resolution (Package.resolved, written by `swift package resolve`) with the
# pins this snapshot is qualified with, and lists what was fetched. The repository tracks no
# lockfile, so the expected pins live here.
import json, sys
from pathlib import Path

expected = {
    "swift-color": {"version": "0.1.1", "revision": "ecd39842dc2a859a720fcafe2ed3c910b4c0d585"},
    "swift-typography": {"revision": "65d86b515fd4461f658757a0da6f73ff8c0497b3"},
    "swift-fonts": {"revision": "3c2d246cff87caad35979d9c962cec0496116b85"},
}
root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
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
checkouts = sorted(p.name for p in (root / ".build" / "checkouts").iterdir()) if (root / ".build" / "checkouts").exists() else []
print("fetched:", ", ".join(checkouts))
sys.exit(1 if failed else 0)
