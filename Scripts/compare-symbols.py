#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Public symbols of Swift-DesignTokens 0.3.0 (module DesignTokens) against the Swift-Styles facade
# (DesignTokens plus the DesignTokensCore it re-exports). Prints what the facade lacks and adds.
#   compare-symbols.py <legacy symbol-graph dir> <facade symbol-graph dir>
# Exit 1 when a 0.3.0 symbol is missing from the facade.
import json, re, sys
from pathlib import Path

def symbols(directory, modules):
    found = {}
    for path in Path(directory).glob("*.symbols.json"):
        module = path.name.split(".")[0].split("@")[0]
        if module not in modules:
            continue
        for s in json.loads(path.read_text())["symbols"]:
            if s.get("accessLevel") not in ("public", "open"):
                continue
            key = (s["kind"]["identifier"].removeprefix("swift."), ".".join(s["pathComponents"]))
            found.setdefault(key, set()).add(normalized("".join(f["spelling"] for f in s.get("declarationFragments", []))))
    return found

def normalized(declaration):
    # Spelling only: `any Decoder` is `Decoder`, `StyleBindings.Palette` inside StyleBindings is `Palette`.
    return re.sub(r"\b[A-Z]\w*\.(?=[A-Z])", "", declaration.replace("any ", ""))

legacy = symbols(sys.argv[1], {"DesignTokens"})
facade = symbols(sys.argv[2], {"DesignTokens", "DesignTokensCore"})
missing = sorted(set(legacy) - set(facade))
added = sorted(set(facade) - set(legacy))
# Overloads share a path: a 0.3.0 declaration is kept when the facade has the same one among them.
changed = sorted(k for k in set(legacy) & set(facade) if not legacy[k] <= facade[k])
print(f"0.3.0 public symbols: {len(legacy)}; facade: {len(facade)}; shared: {len(set(legacy) & set(facade))}")
for kind, path in missing:
    print(f"MISSING {kind} {path}: {sorted(legacy[(kind, path)])}")
for key in changed:
    print(f"CHANGED {key[0]} {key[1]}\n   0.3.0: {sorted(legacy[key])}\n  facade: {sorted(facade[key])}")
print(f"added in the facade: {len(added)}")
for kind, path in added:
    print(f"  + {kind} {path}")
sys.exit(1 if missing or changed else 0)
