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
resources = Path(__file__).resolve().parent.parent / "Sources/DesignTokensCore/TokenData"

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

# Contrast of the semantic roles on the real colours, against the paper they are composed on.
# Light is the Graphics-Design definition and is reported; dark is chosen here and must hold.
def resolve(path, overrides):
    node = overrides.get(path)
    if node is None:
        node = doc
        for key in path.split("."):
            node = node[key]
        node = node["$value"]
    return resolve(node[1:-1], overrides) if isinstance(node, str) else node["components"]

def luminance(c):
    f = lambda x: x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    r, g, b = map(f, c)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def contrast(a, b):
    hi, lo = sorted([luminance(a), luminance(b)], reverse=True)
    return (hi + 0.05) / (lo + 0.05)

dark_file = json.loads((resources / "foundation-semantic-dark.json").read_text())["color"]["semantic"]
modes = {"light": {}, "dark": {f"color.semantic.{k}": v["$value"] for k, v in dark_file.items() if not k.startswith("$")}}
text_roles = ["ink", "muted", "accent", "secondary", "positive", "negative", "warning"]
for mode, overrides in modes.items():
    paper = resolve("color.semantic.paper", overrides)
    for role in text_roles + ["rule", "missing"]:
        ratio = contrast(resolve(f"color.semantic.{role}", overrides), paper)
        need = 4.5 if role in text_roles else None
        ok = need is None or ratio >= need or mode == "light"
        failed |= not ok
        print(f"{'ok  ' if ok else 'LOW '} {mode} {role} on paper {ratio:.2f}:1" + (f" (text, ≥ {need})" if need else " (not text)"))
sys.exit(1 if failed else 0)
