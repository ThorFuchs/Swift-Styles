# Alerts, task boxes and the title block in Typst

Typst has headings, quotes and tables, but no alerts, no task boxes and no subtitle. A document writer draws these with functions of its own, so a show rule of the theme can't reach them. The theme module therefore publishes its values in a Typst state, and the writer's functions read it:

```typst
state("document-styles", (:)).update((
  task-checked: (paint: c.list-marker-checked, size: 12pt),
  alert-note: (
    block: (fill: c.alert-note-fill, stroke: (left: 2pt + c.alert-note), above: 12pt, below: 12pt),
    text: (size: 11pt),
    title: (fill: c.alert-note),
  ),
))
```

| Entry | Content |
| --- | --- |
| `alert-note`, `alert-tip`, `alert-important`, `alert-warning`, `alert-caution` | `block`: arguments of `block`. `text`: arguments of `set text` for title and text. `title`: arguments of `text` for the title. Each may be missing. |
| `document-title`, `document-subtitle`, `document-byline` | `text`, `par`, `block`: arguments of `set text`, `set par` and `block`. `align`: argument of `align`. Each may be missing. |
| `task-checked`, `task-unchecked` | `paint`: color of outline and check mark. `size`: width and height. `fill`: background. Each may be missing. |

A writer puts these over its own defaults:

```typst
#let md-style(element) = state("document-styles", (:)).get().at(element, default: (:))
#let md-alert(kind, title, body) = context {
  let style = (block: (:), title: (:), text: (:)) + md-style("alert-" + kind)
  block(..((width: 100%, inset: (left: 10pt, y: 4pt)) + style.block))[
    #set text(..style.text)
    #text(..((weight: "bold") + style.title), title)#parbreak()#body
  ]
}
```

A line of the [title block](TitleAndContents.md) works the same way:

```typst
#let md-title-line(element, body) = context {
  let style = (block: (:), text: (:), par: (:), align: start) + md-style(element)
  block(width: 100%, ..style.block)[
    #set text(..style.text)
    #set par(..style.par)
    #align(style.align, body)
  ]
}
```

- Without a theme the state is empty and the writer's defaults show. A writer that doesn't read the state draws what it drew before.
- The values belong to the mode the module is used with. Readers should accept entries and keys they don't know.
- The name of the state is `TypstThemeProjector.elementsState`.
- An alert's foreground colors its bar and title. If the theme draws the bar itself, only the title.

## Other rules that depend on the writer

- Numbered lists: the marker of a theme replaces the patterns `1.` and `1)` that a writer names on the list. Other patterns stay.
- Figures use the kinds `md-diagram` and `md-math` for drawn diagrams and formulas.
- Contents: `#outline()` follows the [roles for it](TitleAndContents.md) if the theme sets them.
- Code: `raw` finds the [words of a code block](CodeRoles.md) if the writer names the language. A writer that sets `raw(theme: …)` itself replaces the colors of the theme.
- The text of task items has no rule yet. A theme that sets it gets a loss.
