# A style for other programs

```swift
let export = try StyleExporter.export(style, as: .word, options: .init(pageStyle: style.pageStyle))
let data = try export.fileData()                                 // Petrol.dotx
export.findings                                                  // what Word shows differently
```

| Format | Files | Opens in |
| --- | --- | --- |
| `styleDocument` | `Petrol.styledoc` | Apps with Swift-Styles, as the same [style](StyleDocument.md) |
| `word` | `Petrol.dotx` | Word, as a new document with the styles, page and lists |
| `openDocument` | `Petrol.ott` | LibreOffice Writer, as a new document |
| `css` | `Petrol.css`, or `theme.css` and `page.css` | Browsers; `page.css` needs a formatter for pages |
| `typst` | `theme.typ`, `template.typ`, with a page style `page.typ`, with patterns `style.typ` | Typst |
| `latex` | `theme.sty`, `template.tex`, with a page style `page.sty` | LuaLaTeX |
| `designTokens` | `Petrol.tokens.json` | Tools for DTCG 2025.10 |

- Word and OpenDocument have one mode, chosen in the options. CSS has both and follows `prefers-color-scheme`. Typst and LaTeX modules have both and the template starts with the chosen one.
- `findings` lists what the style sets and the format can't show, and what has to come from elsewhere.
- Fonts are named, not included.

## Archives

Word and OpenDocument templates are ZIP archives. `fileData()` writes them with `ZIPFormat` from [Swift-ZIP](https://github.com/ThorFuchs/Swift-ZIP): entries in the order of `files`, uncompressed and with a fixed date, so the same style always gives the same bytes. In an OpenDocument template `mimetype` comes first. For CSS, Typst and LaTeX with several files, `fileData()` is `nil` and the host writes `files` into a folder.

Only `DocumentStyleTokens` uses Swift-ZIP. `DocumentStyles` and its projectors give the parts of a document and know no archive.

## The export sheet

`StyleExportView(style:)` in `DocumentStylesUI` offers the formats, shows the findings and saves the file or folder.

## Templates for word processors

The styles are those of [Word and OpenDocument documents](OfficeElements.md). A template adds what typing needs:

- Plain text follows a heading.
- `List Bullet` and `List Number` make lists with the markers and indents of the style. LibreOffice calls them `List 1` and `Numbering 1`.
- In OpenDocument the styles have LibreOffice's own names where it has one, such as `Heading 1`, `Quotations` and `Strong Emphasis`, so its menus and its table of contents use them.
- If the page style starts chapters on a new page, `Heading 1` does. In OpenDocument the page is one of the chapter pages. Word can't choose a page from a style, so headers and right-hand pages of chapters stay those of the text.

A template can't hold the look of tables in OpenDocument. In Word it is the table style `Table Grid`.

## Check

`Scripts/check-templates.sh <out-dir>` exports a style with client 16, starts a new document from each template in LibreOffice, types with the styles and checks fonts, colors, lists, headers and pages. It compiles the Typst and LaTeX templates where these are installed. The Word template was not opened in Word itself.
