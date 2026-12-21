#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Compares the foundation that Swift-Styles resolves with Swift-Color's catalogue (client 9 output) with
# the Graphics-Design source: every one of the 414 paths and its value in light, exactly. Dark must have
# the same paths, differ only in the ten semantic roles, and keep every text role at 4.5:1 on its paper.
#   check-foundation.py <foundation-dump.json> <Graphics-Design foundation.tokens.json>
import json, sys

dump = json.load(open(sys.argv[1]))
source = json.load(open(sys.argv[2]))

def tokens(node, prefix=""):
    if isinstance(node, dict) and "$value" in node:
        yield prefix, node
        return
    for key, child in node.items():
        if not key.startswith("$"):
            yield from tokens(child, f"{prefix}.{key}" if prefix else key)

raw = dict(tokens(source))

def resolve(value):
    if isinstance(value, str) and value.startswith("{") and value.endswith("}"):
        return resolve(raw[value[1:-1]]["$value"])
    if isinstance(value, dict) and "fontFamily" in value:
        return {k: resolve(v) for k, v in value.items()}
    return value

def normal(path, value):
    kind = raw[path]["$type"]
    value = resolve(value)
    if kind == "color":
        return {"colorSpace": value["colorSpace"], "components": [float(c) for c in value["components"]], "alpha": float(value["alpha"])}
    if kind == "dimension":
        return {"value": float(value["value"]), "unit": value["unit"]}
    if kind == "typography":
        out = dict(value)
        for key in ("fontSize", "letterSpacing"):
            out[key] = float(out[key]["value"]) if isinstance(out[key], dict) else float(out[key])
        out["lineHeight"] = float(out["lineHeight"])
        return out
    return value

def normal_dump(value):
    if isinstance(value, dict) and "components" in value:
        return {"colorSpace": value["colorSpace"], "components": [float(c) for c in value["components"]], "alpha": float(value["alpha"])}
    if isinstance(value, dict) and "unit" in value:
        return {"value": float(value["value"]), "unit": value["unit"]}
    if isinstance(value, dict) and "lineHeight" in value:
        out = dict(value)
        for key in ("fontSize", "letterSpacing", "lineHeight"):
            out[key] = float(out[key])
        return out
    return value

failures = []
light, dark = dump["light"], dump["dark"]
missing = sorted(set(raw) - set(light))
extra = sorted(set(light) - set(raw))
changed = [p for p in sorted(raw) if p in light and normal(p, raw[p]["$value"]) != normal_dump(light[p])]
print(f"source {len(raw)} paths, resolved light {len(light)}, dark {len(dark)}")
for name, items in (("missing", missing), ("unexpected", extra), ("different", changed)):
    print(f"{name}: {len(items)}" + (f" — {', '.join(items[:8])}" if items else ""))
    if items:
        failures.append(name)
if len(raw) != 414:
    failures.append("source count")
if set(dark) != set(light):
    failures.append("dark paths")
differs = sorted(p for p in light if light[p] != dark[p])
print(f"dark differs in {len(differs)} paths: {', '.join(differs)}")
if differs != sorted(f"color.semantic.{r}" for r in ["accent", "ink", "missing", "muted", "negative", "paper", "positive", "rule", "secondary", "warning"]):
    failures.append("dark scope")

def luminance(c):
    f = lambda x: x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    r, g, b = map(f, c["components"])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

for mode, values in (("light", light), ("dark", dark)):
    paper = luminance(values["color.semantic.paper"])
    for role in ["ink", "muted", "accent", "secondary", "positive", "negative", "warning"]:
        text = luminance(values[f"color.semantic.{role}"])
        ratio = (max(text, paper) + 0.05) / (min(text, paper) + 0.05)
        ok = ratio >= 4.5
        print(f"{'ok  ' if ok else 'LOW '} {mode} {role} {ratio:.2f}:1")
        if not ok:
            failures.append(f"{mode} {role}")
print("FAILED: " + ", ".join(failures) if failures else "all 414 paths and values equal the source")
sys.exit(1 if failures else 0)
