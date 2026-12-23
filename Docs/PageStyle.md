# Page styles

A `PageStyle` is the layout of the pages of a document: paper, margins, columns, headers and footers, and how the cover, the first page of a chapter and empty pages differ. A document has it beside its theme. The two change independently, so one theme serves an A4 report, a book and the screen.

| Question | Answered by |
| --- | --- |
| Which font, size and color does a header have? | The theme, through the roles `page.header`, `page.footer`, `page.number` and `page.watermark` |
| Where does it stand and what does it say? | The page style |
| Which page style does the document use? | `page` in `DocumentStyleOverrides`, by ID or name |

Views without pages ignore the page style. `CSSThemeProjector` and `TypstThemeProjector` write the same output as before.

## Model

- Lengths are `mm`, `pt` or `in`. They are not design tokens: the DTCG resolver reads `px` and `rem` only.
- Margins are `inside` and `outside`. On double-sided pages they swap on verso, and `binding` says which edge of a recto page is bound. `textArea(page:)` gives the area for a page counted from 1.
- Backgrounds name a color of the theme by its meaning (`paper`, `accent`, …), so a page style goes with every theme.
- A header or footer has three places (`inside`, `center`, `outside`) and its own band for verso if needed. The contents are a closed list: document title, author, date, chapter title, section title, page number, page count and fixed words. There is no way to pass CSS or Typst.
- `opener` and `blank` inherit from the base page. In JSON a missing key inherits and `null` removes.
- `validated()` names the part that isn't valid. The JSON has its own `formatVersion`, now 1.

`BuiltinPageStyles` has an A4 report, a US Letter report and a 170 × 240 mm book.

## Typst

```swift
let page = try TypstPageProjector.module(for: BuiltinPageStyles.book, theme: theme)
let info = PageDocumentInfo(title: "Handbook")
let main = TypstThemeProjector.importLines() + TypstPageProjector.importLines(info: info) + body
```

- The show rule of the page style comes after the one of the theme, because both set the page background and the last one wins.
- `#page-cover[…]` is optional and comes first in the document.
- Chapters are the headings of `chapterLevel`. They must not be inside a block, since Typst has no page breaks there.
- `PageDocumentInfo.missing(for:)` lists what the headers ask for and the document doesn't say.
- The module's diagnostics report missing fonts and header, footer, number or cover text below 4.5:1 against the background of each kind of page.

## Theme format 5

The four roles need theme format 5. A theme that doesn't set them keeps its format and its `styleIdentity`. `ThemeLibrary` saves format 4 unless a theme uses a newer role. Apps with an earlier release can't read a theme that sets a page role.

`DocumentStyleRole` has four new cases. A `switch` over it without `default` needs them.

## Check

`Scripts/check-page-style.sh <out-dir>` writes four samples through client 11, compiles them with Typst and measures paper, text area, headers, footers, empty pages, cover and watermark.

## Limits

- Typst is the only target so far. CSS Paged Media, LaTeX, DOCX and ODT have no page style yet.
- There is no studio for page styles, no library for personal ones and no change of single values per document.
- Landscape pages or other columns in the middle of a document, bleed, images as watermarks and gradients as page backgrounds are not in the model.
