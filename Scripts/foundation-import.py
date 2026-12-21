#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Splits the Swift-Graphics-Design foundation set into the part Swift-Styles owns, or checks that the
# bundled files still equal it.
#   foundation-import.py check|write <path to Graphics-Design foundation.tokens.json>
# Swift-Styles owns the dimension, font and typography tokens and the semantic colour aliases.
# The named colours and ramps (concrete colour values) are not copied: they belong in Swift-Color.
# Paths are kept verbatim.
import hashlib, json, sys
from pathlib import Path

mode, source = sys.argv[1], Path(sys.argv[2])
raw = source.read_bytes()
doc = json.loads(raw)
resources = Path(__file__).resolve().parent.parent / "Sources/DesignTokensCore/Resources"

scale = {key: doc[key] for key in ("dimension", "font", "typography")}
semantic = {"color": {"semantic": doc["color"]["semantic"]}}
resolver = {
    "$schema": "https://www.designtokens.org/schemas/2025.10/resolver.json",
    "version": "2025.10",
    "name": "foundation",
    "description": "Graphics-Design foundation scale, families, roles, weights and typography (verbatim paths).",
    "sets": {"foundation": {"sources": [scale]}},
    "resolutionOrder": [{"$ref": "#/sets/foundation"}],
}
files = {
    "foundation-resolver.json": resolver,
    "foundation-semantic-colors.json": semantic,
}

def count(node):
    if isinstance(node, dict) and "$value" in node:
        return 1
    return sum(count(v) for k, v in node.items() if not k.startswith("$")) if isinstance(node, dict) else 0

print("source sha256", hashlib.sha256(raw).hexdigest(), "tokens", count(doc))
print("scale", count(scale), "semantic colors", count(semantic), "left in Swift-Color's domain", count(doc) - count(scale) - count(semantic))
failed = False
for name, value in files.items():
    text = json.dumps(value, indent=2, ensure_ascii=False) + "\n"
    target = resources / name
    if mode == "write":
        target.write_text(text)
    elif not target.exists() or target.read_text() != text:
        failed = True
        print("DIFF", name)
    print(name, hashlib.sha256(text.encode()).hexdigest())
sys.exit(1 if failed else 0)
