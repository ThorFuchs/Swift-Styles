#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Validates documents against an official DTCG schema. The schema and every schema it
# references are fetched once from designtokens.org (a CI check, never part of a build).
#   python3 Scripts/validate-dtcg.py <schema-url> <document>...
import json, sys, urllib.parse, urllib.request
from jsonschema import validators
from referencing import Registry, Resource

cache = {}

def fetch(uri):
    uri = uri.split("#")[0]
    if uri not in cache:
        with urllib.request.urlopen(uri, timeout=30) as response:
            cache[uri] = json.load(response)
    return cache[uri]

def retrieve(uri):
    return Resource.from_contents(fetch(uri))

schema_url = sys.argv[1]
schema = fetch(schema_url)
registry = Registry(retrieve=retrieve)
cls = validators.validator_for(schema)
validator = cls(schema, registry=registry)
print(f"schema {schema_url} ({schema.get('$schema', 'no $schema')})")
failed = False
for path in sys.argv[2:]:
    errors = sorted(validator.iter_errors(json.load(open(path))), key=lambda e: list(e.path))
    for error in errors:
        print(f"FAIL {path} at /{'/'.join(map(str, error.path))}: {error.message}")
    print(f"{'FAIL' if errors else 'ok  '} {path}")
    failed |= bool(errors)
print("fetched:", ", ".join(sorted(cache)))
sys.exit(1 if failed else 0)
