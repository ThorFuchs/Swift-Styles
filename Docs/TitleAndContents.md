# Title block and table of contents

Six roles style what stands before the text of a document.

| Role | Element | Follows, where the theme says nothing |
| --- | --- | --- |
| `document.title` | The title of the document | The first heading, 1.4 times its size |
| `document.subtitle` | The line below it | The text, 1.25 times its size |
| `document.byline` | Author and date | The text, in the muted color |
| `contents.title` | The title of the table of contents | The second heading |
| `contents.entry` | An entry | The text |
| `contents.chapter` | An entry of the first level | `contents.entry`, in bold |

Each role takes `font`, `foreground`, `size`, `weight`, `slant`, `leading`, `before` and `after`. The three lines of the title block and the title of the contents also take `alignment`. `contents.entry` takes `indent`, which is how far each level moves to the right of the one above.

```swift
ThemeRoleStyle(role: .documentTitle, foregroundRef: "color/accent", layout: .init(alignment: .center)),
ThemeRoleStyle(role: .contentsEntry, layout: .init(indent: .token("space/wide"))),
```

A page style has a header, a footer and a cover of its own. These roles don't change them.

## What the writer does

| Target | Title block | Table of contents |
| --- | --- | --- |
| CSS | Classes `document-title`, `document-subtitle`, `document-byline` | `<nav class="contents">`, see below |
| Typst | The entries `document-title`, `document-subtitle`, `document-byline` of the [state](TypstElements.md) | `#outline()` |
| LaTeX | `\maketitle`, with `\subtitle{…}` before it, or `\doctitle{…}`, `\docsubtitle{…}`, `\docbyline{…}` | `\tableofcontents` |
| Word, OpenDocument | The paragraph styles `Title`, `Subtitle`, `Byline` | `TOCHeading` and `TOC1` to `TOC6` |

In HTML the contents are nested lists. The class of an entry stands on its link:

```html
<nav class="contents">
  <p class="contents-title">Contents</p>
  <ol>
    <li><a class="contents-chapter" href="#one">One</a>
      <ol><li><a class="contents-entry" href="#two">Two</a></li></ol>
    </li>
  </ol>
</nav>
```

In Word and OpenDocument the styles don't know the width of the page. The writer sets the tab stop for the page number at the right end of the line.

## Documents that already have them

`#outline()`, `\tableofcontents` and `\maketitle` exist without a theme. They change only if the theme sets one of the roles:

- Any role of the title block changes the whole `\maketitle`. The authors then stand in one line with the date.
- `contents.title` changes the title of the contents, `contents.entry` or `contents.chapter` changes all entries.

The LaTeX package loads `titletoc` only for a theme that sets `contents.entry` or `contents.chapter`.

## Theme format 8

A theme that sets one of the roles needs format 8. All other themes keep their format and their `styleIdentity`. Releases before 0.5 can't read a theme with format 8.

`DocumentStyleRole` has six new cases. A `switch` over it without `default` needs them.

## Limits

- LaTeX puts no dots between a chapter and its page. Typst puts them on every level, as it does without a theme.
- In a LaTeX class with a title page, `\maketitle` puts the title block on that page.
- LibreOffice puts the rest of a line's height above the text, a browser on both sides of it. Lines of different sizes, such as title and subtitle, therefore stand up to 5 points nearer or further apart than in HTML.
