# The style sheet of an e-book

`CSSThemeProjector.epubStylesheet(for:)` writes a theme for the content documents of an EPUB:

```swift
let css = CSSThemeProjector.epubStylesheet(for: resolvedTheme)
```

It carries the same rules as the style sheet of a page. A reading system owns the page, the font size and the color scheme, so four things differ:

| Page | E-book |
| --- | --- |
| Lengths in the units of the theme | `px` becomes `rem`, 16 px each. A reader who enlarges the text also enlarges headings and spacing. Lines keep `px`. |
| The measure of the body limits the line length | The page decides. Figures get `min(100%, …)`, so they fit a narrow screen. |
| One mode per style sheet | Light rules, then the dark rules that differ, in `@media (prefers-color-scheme: dark)`. |
| The document is in `main` | The document is in `body`. Pass `scope` for another element. |

Put the sheet after the default CSS of the EPUB writer. It sets only what the theme has an answer for.

## Limits

- Fonts are named, not included. Without the font on the device, the generic family shows.
- A reading system can override colors, fonts and spacing with the reader's settings, and not every one reports a dark color scheme.
- `ThemeTarget.css` answers for this sheet too, except for the measure of the body, which it leaves to the page.
- Pages and running headers of a [page style](PageStyle.md) don't apply to reflowable books.
