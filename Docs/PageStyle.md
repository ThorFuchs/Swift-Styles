# Page styles

A `PageStyle` is the layout of the pages of a document: paper, margins, columns, headers and footers, and how the cover, the first page of a chapter and empty pages differ. A document has it beside its theme. The two change independently, so one theme serves an A4 report, a book and the screen.

| Question | Answered by |
| --- | --- |
| Which font, size and color does a header have? | The theme, through the roles `page.header`, `page.footer`, `page.number` and `page.watermark` |
| Where does it stand and what does it say? | The page style |
| Which page style does the document use? | `page` in `DocumentStyleOverrides`, by ID or name |

Views without pages ignore the page style. `CSSThemeProjector` and `TypstThemeProjector` don't know it.

## Model

- Lengths are `mm`, `pt` or `in`. They are not design tokens: the DTCG resolver reads `px` and `rem` only.
- Margins are `inside` and `outside`. On double-sided pages they swap on verso, and `binding` says which edge of a recto page is bound. `textArea(page:)` gives the area for a page counted from 1.
- Backgrounds name a color of the theme by its meaning (`paper`, `accent`, …), so a page style goes with every theme.
- A header or footer has three places (`inside`, `center`, `outside`) and its own band for verso if needed. The contents are a closed list: document title, author, date, chapter title, section title, page number, page count and fixed words. There is no way to pass CSS, Typst or LaTeX.
- `opener` and `blank` inherit from the base page. In JSON a missing key inherits and `null` removes.
- `bleed` is how far backgrounds go beyond the cut edge, for a print shop. It is zero unless a style sets it. All other lengths count from the cut edge.
- `landscape` and `index` say how the pages of [marked parts](#landscape-pages-and-an-index) differ from the base page.
- `validated()` names the part that isn't valid. The JSON has its own `formatVersion`. A style with `bleed`, `landscape` or `index` has version 2 and needs 0.6. All others keep version 1, their JSON and their `pageIdentity`.

`BuiltinPageStyles` has an A4 report, a US Letter report and a 170 × 240 mm book.

## Landscape pages and an index

A document can mark a part as `PageSection.landscape`, such as a wide table, or as `PageSection.index`. The part starts and ends on a new page. Headers, footers, background and watermark stay the same, and the page numbers run on.

| | Paper | Margins | Columns |
| --- | --- | --- | --- |
| `landscape` | turned | those of the base page, or turned with the paper if they leave no room | one |
| `index` | the same | those of the base page | two, or one if the page is too narrow |

`PageSectionLayout` replaces margins and columns. `style(of:)` gives the style that applies in a part.

A part may start with the heading of a chapter. Then it starts like any other chapter, on recto if the style says so, and its first page is an opener. The document says so, because the page break comes before the part:

| Target | A part | It starts a chapter |
| --- | --- | --- |
| Typst | `#page-landscape[…]`, `#page-index[…]` | `#page-index(chapter: true)[…]` |
| LaTeX | the environments `pagestylelandscape` and `pagestyleindex` | `\begin{pagestyleindex}[chapter]` |
| CSS | `section.page-landscape`, `section.page-index` | also the class `page-chapter` |
| DOCX | `sectionProperties(.landscape, …)`, then `.continuation` for the text after it | `startsChapter: true` |
| ODT | `master(of: .landscape)`, then `continuationMaster` | `startsChapter: true` |

In CSS these sections stand beside the ones of the chapters, not in them. A part and the text after it name their chapter: `<section class="page-landscape page-chapter-2">`, then `<section class="page-text page-chapter-2">`.

A part can't contain another one.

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
- A page with bleed is larger than the paper and names the cut edge as its TrimBox. This needs Typst 0.15.
- The module's diagnostics report missing fonts and header, footer, number or cover text below 4.5:1 against the background of each kind of page.

## LaTeX

```swift
let page = try LaTeXPageProjector.package(for: BuiltinPageStyles.book, theme: theme)  // page.sty
let preamble = LaTeXPageProjector.importLines(info: info, firstHeading: .section)
```

- The package is for LuaLaTeX and LaTeX 2022-06 or newer. It uses fontspec, geometry, xcolor, graphicx and, for three or more columns, multicol.
- It only knows pages. Text, headings and lists are up to the document or a package loaded before it. Headings keep their definition; the package adds the page break and notes the title for the header.
- `\begin{pagestylecover}…\end{pagestylecover}` is optional and comes first in the document.
- `firstHeading` says whether level 1 is `\section` or `\chapter`.
- Titles in the header and the page count come from the previous run, so a document needs two.
- With bleed, `\paperwidth` and `\paperheight` include it, and the PDF names the cut edge as its TrimBox.
- LaTeX looks for the theme's fonts among the installed ones. For a missing font it writes a warning and uses the document's font.

## CSS

```swift
let sheet = try CSSPageProjector.stylesheet(
    for: BuiltinPageStyles.book, theme: theme,
    options: .init(renderer: .chromium, info: info, chapters: ["Basics", "Usage"]))
for loss in sheet.losses { print(loss.part, loss.reason) }
```

The style sheet comes after the one of the theme and has no effect on screens. It needs the cover in `section.page-cover`, each chapter in `section.page-chapter.page-chapter-N` and other text in `section.page-text`.

What arrives depends on the program that makes the pages:

| | `pagedMedia` (WeasyPrint 70) | `chromium` (159) |
| --- | --- | --- |
| Paper, mirrored margins, columns, cover | yes | yes |
| Header and footer | yes | yes |
| Chapter title | read from the page | from `chapters`; not if chapters run on |
| Section title | yes | no |
| Chapters on recto, empty pages | yes | next page, none left empty |
| First page of a chapter | yes | like any other page |
| Landscape pages, index | yes | yes; one that starts a chapter does so on the next page |
| Bleed | yes, with TrimBox | no |
| Watermark | for each kind of page | on every page, centered on the text |
| Page count when the numbers don't start at 1 | the number of pages | the number of pages |

`losses` lists what applies to the style. In both, a place of a header or footer has one look, so a page number beside words looks like them. The size of a watermark that fits the page is an estimate, because CSS can't measure words.

Safari prints no headers and footers from CSS. There is no renderer for it, and nothing here was tested with it.

## Theme format 5

The four roles need theme format 5. A theme that doesn't set them keeps its format and its `styleIdentity`. `ThemeLibrary` saves format 4 unless a theme uses a newer role. Apps with an earlier release can't read a theme that sets a page role.

`DocumentStyleRole` has four new cases. A `switch` over it without `default` needs them.

## Library and studio

- `PageStyleLibrary` keeps personal page styles as JSON files next to the built-in ones. It never writes a built-in style, a file another window saved in the meantime or a file it can't read.
- `PageStudio` in `DocumentStyles` is the state of a studio window without a user interface: a draft with undo for each style, the reason why a draft isn't valid, duplicate, save, revert, remove and import.
- `PageSketch` places columns, header, footer and watermark of sample pages, so that a preview needs no typesetter. The text is a placeholder and fonts are the system's idea of the theme. The PDF is the reference.
- `PageStudioView` in `DocumentStylesUI` is the window for Apple platforms: styles on the left, sample pages as spreads in the middle, settings on the right. The host gives it the theme and the title of the document.

```swift
let library = try PageStyleLibrary.forApplication("Reader/Page Styles")
PageStudioView(model: PageStudioModel(library: library, selection: current.id, theme: theme))
```

`setSides(_:)` turns a two-sided style into a one-sided one: it drops the bands of verso pages and starts chapters on a new page instead of recto.

A document that names a personal style needs it in the library of the computer that prints it. The library doesn't copy styles into documents.

## Word and OpenDocument

`DOCXPageProjector` and `ODTPageProjector` write the parts of a file that belong to its pages. The text, the other styles and the package stay with the program that writes the document.

```swift
let word = try DOCXPageProjector.parts(for: BuiltinPageStyles.book, theme: theme, info: info)
word.files                                             // headers and footers, for word/
word.sectionProperties(.chapter, isFirst: true)        // w:sectPr at the end of a chapter
let text = try ODTPageProjector.parts(for: BuiltinPageStyles.book, theme: theme, info: info)
text.automaticStyles + text.masterStyles               // for styles.xml
text.chapterMaster                                     // style:master-page-name of a chapter's heading
```

- In DOCX the cover and each chapter that starts on a new page are sections. In ODT the paragraph that starts them names a master page. Client 11 writes a small file of each kind.
- Titles in headers come from paragraphs with Word's `heading 1` to `heading 6` or from `text:h` with its outline level.
- The page color is a shape behind the text in DOCX, because Word prints the document's background only if asked to. The watermark is a shape of the kind Word writes itself. In ODT both are the page's background.
- Theme fonts are named, not embedded. System fonts become Times New Roman, Arial or Courier New.
- `losses` lists what differs. Neither format has bleed, so the pages are as large as the paper. A medium weight becomes regular and a semibold one bold. The pages that Word and LibreOffice insert before a recto chapter stay white, without header or watermark. The number of pages is counted, whatever the first number is. Before the first section of a chapter, Word shows another section's title and LibreOffice the chapter's.

## Check

`Scripts/check-page-style.sh <out-dir> [target …]` writes six samples through client 11, turns them into PDF with Typst, LuaLaTeX, WeasyPrint, Chromium and, for DOCX and ODT, LibreOffice and measures paper, text area, columns, headers, footers, empty pages, cover, watermark, landscape pages, index and bleed. The same measurements apply to every target, except where the table above names a difference.

On macOS, client 6 opens a Page Studio window. It checks duplicate, undo and save with the keyboard, that an invalid style and a second window's save are refused and that every setting has an accessible name, and writes a screenshot per section.

## Limits

- The Word parts were checked with LibreOffice 24.2 only, not with Word itself.
- In a DOCX file, LibreOffice shows the running header and footer on an opener when it inserts an empty page before it and the section before that has no opener of its own, such as the cover or a landscape part. In ODT the opener is right.
- LaTeX writes a medium weight as regular and a semibold one as bold, and reports it. The package was checked with TeX Live 2023 only.
- In classes with `\chapter`, LaTeX starts a chapter on a new page even if the page style lets it run on.
- A document names a page style as a whole. It can't change single values of it.
- Crop marks, images as watermarks and gradients as page backgrounds are not in the model.
