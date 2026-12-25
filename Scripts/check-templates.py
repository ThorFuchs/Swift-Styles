#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Starts documents from the templates of check-templates.sh in LibreOffice: check-templates.py <out-dir>"""
import os
import pathlib
import signal
import subprocess
import sys
import time

import uno
from com.sun.star.beans import PropertyValue

out = pathlib.Path(sys.argv[1]).resolve()
failures = []


def check(ok, what):
    print("ok  " if ok else "FAIL", what)
    if not ok:
        failures.append(what)


def option(name, value):
    result = PropertyValue()
    result.Name, result.Value = name, value
    return result


pipe = f"templates{time.time_ns()}"
office = subprocess.Popen(
    ["soffice", f"-env:UserInstallation=file://{out}/libreoffice", "--headless", "--norestore", f"--accept=pipe,name={pipe};urp;"],
    start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    local = uno.getComponentContext()
    resolver = local.ServiceManager.createInstanceWithContext("com.sun.star.bridge.UnoUrlResolver", local)
    for _ in range(120):
        try:
            context = resolver.resolve(f"uno:pipe,name={pipe};urp;StarOffice.ComponentContext")
            break
        except Exception:
            time.sleep(0.5)
    desktop = context.ServiceManager.createInstanceWithContext("com.sun.star.frame.Desktop", context)

    for case in ("light", "dark", "book", "plain"):
        dark = case == "dark"
        ink, accent, paper, quote = (0xE6ECEB, 0x6CC5CC, 0x101818, 0x18403F) if dark else (0x22302F, 0x0B5C63, 0xFBFAF7, 0xD5E8E6)
        for kind in ("dotx", "ott"):
            name = f"{case}.{kind}"
            document = desktop.loadComponentFromURL(
                (out / case / f"template.{kind}").as_uri(), "_blank", 0, (option("Hidden", True), option("AsTemplate", True)))
            check(document.URL == "", f"{name}: opens as a new document")
            styles = document.StyleFamilies.getByName("ParagraphStyles")
            words = document.StyleFamilies.getByName("CharacterStyles")

            text = document.Text
            cursor = text.createTextCursor()
            quotes = "Quote" if kind == "dotx" and styles.hasByName("Quote") else "Quotations"
            strong = "Strong" if kind == "dotx" and words.hasByName("Strong") else "Strong Emphasis"
            # LibreOffice reads Word’s “List Bullet” and “List Number” as its own first list styles.
            lines = [
                ("Title", "Sample title"), ("Heading 1", "First chapter"), ("Standard", "Plain words."), (quotes, "Quoted words."),
                ("List 1", "bullet-one"), ("List 1", "bullet-two"), ("Numbering 1", "entry-one"),
                ("Numbering 1", "entry-two"), ("Heading 1", "Second chapter"), ("Standard", "Last words."),
            ]
            for index, (style, line) in enumerate(lines):
                cursor.gotoEnd(False)
                if not styles.hasByName(style):
                    sys.exit(f"{name}: no style {style} among {sorted(styles.ElementNames)}")
                cursor.ParaStyleName = style
                text.insertString(cursor, line, False)
                if index + 1 < len(lines):
                    text.insertControlCharacter(cursor, 0, False)

            heading, body = styles.getByName("Heading 1"), styles.getByName("Standard")
            check(heading.CharFontName == "Liberation Serif" and heading.CharColor == accent and heading.CharWeight > 140,
                  f"{name}: Heading 1 has the font, color and weight of the style")
            check(body.CharFontName == "DejaVu Sans" and body.CharColor == ink and abs(body.CharHeight - 12) < 0.1,
                  f"{name}: plain text has the font, color and size of the style")
            check(styles.getByName(quotes).ParaBackColor == quote, f"{name}: a quote has its background")
            check(words.getByName(strong).CharColor == accent, f"{name}: strong words have their color")
            following = styles.getByName(heading.FollowStyle)
            check(following.CharFontName == "DejaVu Sans" and following.CharColor == ink and following.ParaBottomMargin == body.ParaBottomMargin,
                  f"{name}: {heading.FollowStyle} after a heading looks like plain text")

            paragraphs, items = {}, text.createEnumeration()
            while items.hasMoreElements():
                paragraph = items.nextElement()
                paragraphs[paragraph.String] = paragraph
            check([paragraphs[line].ListLabelString for line in ("entry-one", "entry-two")] == ["1.", "2."], f"{name}: a numbered list counts")

            pages = document.StyleFamilies.getByName("PageStyles")
            page = pages.getByName(paragraphs["Plain words."].PageStyleName)
            if kind == "ott" or case != "plain":
                check(page.BackColor == paper, f"{name}: the page has the color of the paper ({page.DisplayName}, {page.BackColor & 0xFFFFFF:06X})")
            if case != "plain":
                check(page.FooterIsOn or page.HeaderIsOn, f"{name}: the page has a header or footer")

            pdf = out / case / f"{kind}.pdf"
            document.storeToURL(pdf.as_uri(), (option("FilterName", "writer_pdf_Export"),))
            document.close(True)
            shown = subprocess.run(["pdftotext", "-layout", pdf, "-"], capture_output=True, text=True, check=True).stdout
            sheets = [sheet for sheet in shown.split("\f") if sheet.strip()]
            check(all(line in shown for _, line in lines), f"{name}: all text is in the PDF")
            check("• bullet-one" in shown, f"{name}: a list has a marker")
            # A running header repeats the chapter's name, so the text of each chapter tells its page.
            chapters = [next(i for i, sheet in enumerate(sheets) if line in sheet) for line in ("Sample title", "Plain words.", "Last words.")]
            check(chapters == ([0, 1, 2] if case == "book" else [0, 0, 0]),
                  f"{name}: chapters {'start' if case == 'book' else 'do not start'} a page")
    try:
        desktop.terminate()
    except Exception:
        pass
finally:
    # `soffice` is a script that starts the program.
    try:
        os.killpg(office.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass

for case in ("light", "dark", "book", "plain"):
    for pdf in (out / case / "typst.pdf", out / case / "latex" / "template.pdf"):
        if pdf.exists():
            shown = subprocess.run(["pdftotext", pdf, "-"], capture_output=True, text=True, check=True).stdout
            check("Heading" in shown and "Text." in shown, f"{case}: {pdf.name} shows the sample")

print(f"{len(failures)} failures")
sys.exit(1 if failures else 0)
