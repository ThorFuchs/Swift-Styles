#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Packs an unpacked Word or OpenDocument text: pack-document.py <folder> <name.docx|name.odt>"""
import pathlib
import sys
import zipfile

folder = pathlib.Path(sys.argv[1])
target = folder / sys.argv[2]
parts = sorted(
    p.relative_to(folder).as_posix() for p in folder.rglob("*")
    if p.is_file() and (p.suffix in (".xml", ".svg") or p.name.endswith(".rels") or p.name == "mimetype"))
# OpenDocument wants its type first and uncompressed.
parts.sort(key=lambda name: name != "mimetype")
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
    for name in parts:
        kind = zipfile.ZIP_STORED if name == "mimetype" else zipfile.ZIP_DEFLATED
        archive.write(folder / name, name, compress_type=kind)
