#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Measures the compiled page style samples: paper, text area, headers, footers and backgrounds."""
import glob
import re
import sys

from PIL import Image

target = sys.argv[2]
out = f"{sys.argv[1]}/{target}"
print(f"== {target}")
MM = 72 / 25.4
failures = 0
# LibreOffice reads both. It leaves inserted pages without color and watermark.
office = target in ("docx", "odt")


def check(name, ok, detail=""):
    global failures
    if not ok:
        failures += 1
    print(("ok   " if ok else "FAIL ") + name + (f": {detail}" if detail and not ok else ""))


# Chromium lays pages out in whole CSS pixels.
def near(a, b, tolerance=1.2 if target == "chromium" else 0.6):
    return abs(a - b) <= tolerance


class Page:
    def __init__(self, size, words, top, bottom, image):
        self.width, self.height = size
        self.head = [w for w in words if w[3] <= top]
        self.foot = [w for w in words if w[1] >= self.height - bottom]
        self.body = [w for w in words if w[3] > top and w[1] < self.height - bottom]
        self.image = image

    @staticmethod
    def text(words):
        return " ".join(w[4] for w in words)

    @property
    def left(self):
        return min(w[0] for w in self.body)


def pages(case, top, bottom):
    source = open(f"{out}/{case}/main.html.txt", encoding="utf-8").read()
    images = sorted(glob.glob(f"{out}/{case}/page-*.png"))
    result = []
    for block, image in zip(re.findall(r"<page .*?</page>", source, re.S), images):
        size = tuple(float(v) for v in re.search(r'width="([\d.]+)" height="([\d.]+)"', block).groups())
        words = [(*map(float, m[:4]), m[4]) for m in re.findall(
            r'<word xMin="([\d.-]+)" yMin="([\d.-]+)" xMax="([\d.-]+)" yMax="([\d.-]+)">(.*?)</word>', block)]
        # The watermark is checked in the picture. Its letters are taller than any line,
        # and a formatter can place them one by one.
        words = [w for w in words if w[3] - w[1] < 60 and not (case == "draft" and set(w[4]) <= set("DRAFT"))]
        result.append(Page(size, words, top, bottom, Image.open(image).convert("RGB")))
    return result


# The book: cover, empty verso, chapter on recto, mirrored margins, an empty page before the next chapter.
inside, outside, width = 20 * MM, 28 * MM, 170 * MM
book = pages("book", 24 * MM, 30 * MM)
check("book paper", near(book[0].width, width) and near(book[0].height, 240 * MM))
openers = [i for i, p in enumerate(book, 1) if p.body and p.text(p.body).startswith(("Basics", "Interlude", "Usage"))]
blanks = [i for i, p in enumerate(book, 1) if not p.body]
if target == "chromium":
    # Chapters start on the next page, and their first page looks like the others.
    check("chapters on new pages", len(openers) == 3 and not blanks, (openers, blanks))
    firsts, openers = openers, []
else:
    check("chapters on recto", len(openers) == 3 and all(i % 2 for i in openers), openers)
    firsts = openers
check("empty pages before the chapters", target == "chromium" or {openers[0] - 1, openers[2] - 1} <= set(blanks) <= {i - 1 for i in openers}, blanks)
check("empty pages have no header or footer", all(not book[i - 1].head and not book[i - 1].foot for i in blanks))
check("cover without header and footer", not book[0].head and not book[0].foot)
check("cover in the accent color", book[0].image.getpixel((2, 2)) == (0x17, 0x63, 0x6A), book[0].image.getpixel((2, 2)))
check("pages in the paper color", book[2 if office else 1].image.getpixel((2, 2)) == (0xF8, 0xF7, 0xF2))
for number, page in enumerate(book[1:], 2):
    if number in blanks:
        continue
    recto = number % 2 == 1
    left = inside if recto else outside
    check(f"book {number} text at the {'inside' if recto else 'outside'} margin", near(page.left, left), page.left)
    if target == "docx" and number == 3:
        # LibreOffice shows the running header on an opener right after the cover's section, in DOCX only.
        check("book 3 text at the top margin", near(page.body[0][1], book[6].body[0][1]), page.body[0])
        continue
    if number in openers:
        check(f"book {number} opener", not page.head and page.text(page.foot) == str(number)
              and near((page.foot[0][0] + page.foot[0][2]) / 2, left + (width - inside - outside) / 2))
        continue
    chapter = "Usage" if number >= firsts[2] else "Interlude" if number >= firsts[1] else "Basics"
    title = "Handbook “A\\B” #1"
    check(f"book {number} header", page.text(page.head) == (chapter if recto else title), page.text(page.head))
    check(f"book {number} page number", page.text(page.foot) == str(number), page.text(page.foot))
    for part, words in (("header", page.head), ("page number", page.foot)):
        edge = near(words[-1][2], width - outside) if recto else near(words[0][0], outside)
        check(f"book {number} {part} at the outside edge", edge, words)

# The draft: bound on the right, two columns, roman numbers from iv on a recto page, a watermark except on openers.
draft = pages("draft", 24 * MM, 30 * MM)
roman = "iv v vi vii viii ix x xi xii xiii xiv xv xvi xvii xviii".split()
# CSS and word processors count the pages, the others show the number of the last one.
last = "i ii iii iv v vi vii viii ix x xi xii xiii xiv xv".split()[len(draft) - 1] if target in ("weasyprint", "chromium") or office else roman[len(draft) - 1]
for number, page in enumerate(draft, 1):
    if not page.body:
        check(f"draft {number} empty page", number % 2 == 0 and not page.head and not page.foot)
        continue
    left = outside if number % 2 else inside
    check(f"draft {number} mirrored for a right binding", near(page.left, left), page.left)
    check(f"draft {number} number", page.text(page.foot) == f"{roman[number - 1]} of {last}", page.text(page.foot))
second = outside + (width - inside - outside + 6 * MM) / 2
check("draft second column", any(near(w[0], second) for w in draft[0].body), second)


def marked(page):
    """Whether the page shows the watermark: the accent color at 12 % on the paper."""
    paper = page.image.getpixel((2, 2))
    tint = [round(0.12 * a + 0.88 * p) for a, p in zip((0x17, 0x63, 0x6A), paper)]
    pixels = page.image.tobytes()
    return sum(1 for i in range(0, len(pixels), 3)
               if all(abs(pixels[i + k] - tint[k]) <= 2 for k in range(3))) > 200


for number, page in enumerate(draft, 1):
    opener = page.text(page.body).startswith(("Basics", "Interlude", "Usage"))
    if target != "chromium":
        bare = opener or office and not page.body
        check(f"draft {number} {'no ' if bare else ''}watermark", marked(page) != bare)
    else:
        check(f"draft {number} watermark", marked(page))
check("no watermark in the book", not any(marked(p) for p in book[1:]))

a4 = pages("a4", 25 * MM, 25 * MM)
check("A4 paper", near(a4[0].width, 210 * MM) and near(a4[0].height, 297 * MM))
check("A4 margins on every page", all(near(p.left, 22 * MM) and not p.head for p in a4))
check("A4 numbers", [p.text(p.foot) for p in a4] == [str(i + 1) for i in range(len(a4))])
letter = pages("letter", 72, 72)
check("Letter landscape", near(letter[0].width, 792) and near(letter[0].height, 612))
if office:
    # Word looks ahead for a chapter, OpenDocument takes the title at the top of the page.
    first = "Report Part" if target == "docx" else "Report Title"
    check("chapters at level 2", [letter[0].text(letter[0].head), letter[-1].text(letter[-1].head)] == [first, "Report Part"],
          [p.text(p.head) for p in letter])
else:
    check("chapters at level 2", [p.text(p.head) for p in letter][0] == "Report"
          and all(p.text(p.head) == "Report Part" for p in letter if "Part" in p.text(p.body)
                  or p is letter[-1]) or target == "chromium", [p.text(p.head) for p in letter])
third = 72 + 2 * (792 - 144 + 18) / 3
check("Letter third column", any(near(w[0], third) for w in letter[0].body), third)

print(f"{failures} failures")
sys.exit(1 if failures else 0)
