# A theme in Word and OpenDocument

```swift
let word = DOCXThemeProjector.parts(for: resolved, mode: .light)
word.styles                                  // word/styles.xml
word.background + word.settings              // the color of the paper
let text = ODTThemeProjector.parts(for: resolved, mode: .light)
text.styles                                  // office:styles in styles.xml
text.tableStyles                             // office:automatic-styles in content.xml
text.settings                                // settings.xml
```

The projectors write named styles. Someone who opens the document finds them in the list of styles and can change them there. The text, the lists and the package stay with the program that writes the document. Headers, footers and margins come from the [page style](PageStyle.md), whose parts go into the same file.

- A document has one mode. It doesn't switch to dark by itself.
- Lengths are CSS pixels, 0.75 points each.
- Fonts are named, not embedded. System fonts become Times New Roman, Arial or Courier New.

## Styles

| Style | Element | Note |
| --- | --- | --- |
| `Normal` | A paragraph | |
| `Heading1` to `Heading6` | Headings | In Word with the names `heading 1` to `heading 6`, which page headers look for. |
| `Title`, `Subtitle`, `Byline` | The [title block](TitleAndContents.md) or a cover | |
| `TOCHeading`, `TOC1` to `TOC6` | The [table of contents](TitleAndContents.md) | In Word with the names `TOC Heading` and `toc 1` to `toc 6`. The writer sets the tab stop for the page number. |
| `Quote` | A quote | |
| `AlertNote`, `AlertTip`, `AlertImportant`, `AlertWarning`, `AlertCaution` | The text of an alert | |
| `AlertNoteTitle`, `AlertTipTitle`, `AlertImportantTitle`, `AlertWarningTitle`, `AlertCautionTitle` | The title of an alert | |
| `Code` | A code block | One paragraph with line breaks. |
| `DisplayMath`, `Diagram`, `Image` | A formula, a diagram or a picture of its own | |
| `Caption` | A caption | |
| `ListItem`, `TaskItem` | A paragraph in a list | |
| `TableHeader`, `TableText` | A paragraph in a cell | |
| `FootnoteText` | A footnote | |
| `Rule` | A thematic break | An empty paragraph. |
| `RendererDiagnostic`, `UnsupportedContent` | Placeholders | |
| `Strong`, `Emphasis`, `Strikethrough`, `Hyperlink`, `InlineCode` | Words | |
| `CodeKeyword`, `CodeString`, `CodeNumber`, `CodeComment`, `CodeName` | [Words of a code block](CodeRoles.md) | Inside a paragraph with the style `Code` |
| `FootnoteReference` | The number of a footnote in the text | |
| `CheckedMarker`, `UncheckedMarker` | The box of a task | The writer puts ☒ or ☐ in it. |
| `InlineMath` | A formula in a line, written as text | Word only |
| `Grid` | A table | Word only |
| `Table`, `HeaderCell`, `BodyCell` | A table and its cells | OpenDocument only |
| `Bullet`, `NumberDot`, `NumberParen`, `Task` | Lists | OpenDocument only |
| `BoxBullet`, `BoxNumberDot`, `BoxNumberParen` | Lists directly in a box | OpenDocument only |

## What the writer does

**Words with several styles.** In OpenDocument they stand in nested `text:span` elements. In Word a run has one character style, so there is one for each set of roles. Its ID joins the roles in the order `Strong`, `Emphasis`, `Strikethrough`, `Hyperlink`, `InlineCode`, for example `StrongInlineCode`. After `w:rStyle` the writer adds `directProperties[id]`. Without them Word turns bold off where a bold word stands in a bold heading.

**Several paragraphs in one box.** The style of a quote or an alert has the space around the whole. Between two of its paragraphs the writer sets the space itself: `layout.paragraphGap` after the first and 0 before the second. In OpenDocument it always writes both `fo:margin-top` and `fo:margin-bottom`, because LibreOffice takes a missing one as 0. `layout.boxes` has the values of the styles.

**Lists.** `layout.unorderedList` and `layout.orderedList` say how far a level is indented and how much space stands around it, `layout.itemSpacing` what stands between items. In Word the writer builds a level from them and from `unorderedList` or `orderedList`:

```xml
<w:numFmt w:val="format"/><w:suff w:val="suffix"/><w:lvlText w:val="text."/><w:lvlJc w:val="justification"/>
<w:pPr><w:ind w:left="indent" w:hanging="hanging"/></w:pPr> <!-- then runProperties -->
```

A list inside a box adds the `indent` of the box. Its paragraphs keep the style of the box, and both programs draw the box from the start of the first line, not from the indent. So that the box stays in one piece, let the first line hang by the whole `indent` of the list:

- In Word align the marker left and start every other paragraph of the item with a tab.
- In OpenDocument use the list styles `BoxBullet`, `BoxNumberDot` and `BoxNumberParen`. They put nothing after the marker, so every paragraph of the item starts with a tab, and its style has a tab stop at the `indent` of the box.

A list inside such a list moves its box to the right.

A task has no marker. In Word its paragraph is only indented, in OpenDocument it stands in the list `Task`.

**Tables.** In Word a table has no space around it. The writer puts an empty paragraph with an exact line height before and after it, as high as `layout.tableBefore` less the paragraph gap and `layout.tableAfter`. The `w:tblLook` of the table needs `w:firstRow="1"`.

**Figures.** `layout.figureWidths` limits the width of pictures and diagrams.

**Formulas.** In Word the runs of an equation take `mathProperties` and the paragraph `mathAlignment`. In OpenDocument a formula is an object that knows nothing of the text around it. The writer wraps its MathML content, inside `semantics`, in an `mstyle` element with the attributes of `mathProperties`.

**The paper.** Word shows `background` on the screen and prints it only if asked to. The parts of a page style bring a color that Word prints, so with a page style the writer leaves out `background`, `settings` and `pageProperties` of the theme.

## What differs

`losses(in: .docx)` and `losses(in: .odt)` list what a theme sets and the document can't show. See [what each target supports](TargetSupport.md).

- Boxes have square corners.
- A gradient becomes the color in its middle.
- A medium weight becomes regular and a semibold one bold.
- Word draws lines up to 12 points wide and up to 31 points away from the text. Wider ones are narrowed.
- In Word the box around words has the same line on all sides. A line on some sides only is left out.
- Formulas use the math font of the program. In OpenDocument a formula in a heading or a colored box keeps the size and color of the body text, unless the theme sets its own.
- Numbers with a leading zero are written in a form that LibreOffice knows. Other programs may count 1, 2, 3.

## Check

`Scripts/check-office-theme.sh <out-dir>` writes a sample with client 15 as DOCX, ODT and HTML in light and dark and turns it into PDF with LibreOffice and Chromium. It checks that all text is there, that fonts and colors are the theme's and that the distances between lines, boxes, list items and table rows are those of the HTML page, within 1.5 points.

The Word document was checked with LibreOffice 24.2 and against the schema of ISO/IEC 29500, not with Word itself. The OpenDocument text follows the schema of ODF 1.3 except for the lines around words and the paper color up to the edge, which are extensions of LibreOffice.
