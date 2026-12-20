// Theme “Petrol draft”, revision 1, made by Swift-Styles.
// Applying a theme again replaces this file.
//
// Use it at the top of the main file:
//   #import "theme.typ": theme
//   #show: theme
// or with the dark colors: #show: theme.with(mode: "dark")

#let theme-colors = (
  light: (
    paper: rgb("#F5F9F9"),
    ink: rgb("#0B3C44"),
    accent: rgb("#0B3C44"),
    muted: rgb("#0B3C44"),
    rule: rgb("#0B3C44"),
    code: rgb("#F5F9F9"),
    body: rgb("#0B3C44"),
    heading-1: rgb("#0B3C44"),
    link: rgb("#0B3C44"),
    paragraph: rgb("#0B3C44"),
    inline-code-fill: rgb("#F5F9F9"),
    thematic-break: rgb("#0B3C44"),
    list-marker-checked: rgb("#0B3C44"),
    list-marker-checked-fill: rgb("#F5F9F9"),
    list-marker-unchecked: rgb("#0B3C44"),
    list-marker-unchecked-fill: rgb("#F5F9F9"),
    table: rgb("#0B3C44"),
    table-header-row-fill: rgb("#F5F9F9"),
    figure-caption: rgb("#0B3C44"),
    renderer-diagnostic: rgb("#0B3C44"),
    unsupported-content-placeholder: rgb("#0B3C44"),
    alert-note: rgb("#0969DA"),
    alert-tip: rgb("#1A7F37"),
    alert-important: rgb("#8250DF"),
    alert-warning: rgb("#9A6700"),
    alert-caution: rgb("#D1242F"),
    palette: (rgb("#0B3C44"), rgb("#E69F00"), rgb("#56B4E9"), rgb("#009E73"), rgb("#F0E442"), rgb("#0072B2"), rgb("#D55E00"), rgb("#CC79A7")),
  ),
  dark: (
    paper: rgb("#0B3C44"),
    ink: rgb("#CFE7E9"),
    accent: rgb("#CFE7E9"),
    muted: rgb("#CFE7E9"),
    rule: rgb("#CFE7E9"),
    code: rgb("#0B3C44"),
    body: rgb("#CFE7E9"),
    heading-1: rgb("#CFE7E9"),
    link: rgb("#CFE7E9"),
    paragraph: rgb("#CFE7E9"),
    inline-code-fill: rgb("#0B3C44"),
    thematic-break: rgb("#CFE7E9"),
    list-marker-checked: rgb("#CFE7E9"),
    list-marker-checked-fill: rgb("#0B3C44"),
    list-marker-unchecked: rgb("#CFE7E9"),
    list-marker-unchecked-fill: rgb("#0B3C44"),
    table: rgb("#CFE7E9"),
    table-header-row-fill: rgb("#0B3C44"),
    figure-caption: rgb("#CFE7E9"),
    renderer-diagnostic: rgb("#CFE7E9"),
    unsupported-content-placeholder: rgb("#CFE7E9"),
    alert-note: rgb("#4493F8"),
    alert-tip: rgb("#3FB950"),
    alert-important: rgb("#AB7DF8"),
    alert-warning: rgb("#D29922"),
    alert-caution: rgb("#F85149"),
    palette: (rgb("#CFE7E9"), rgb("#E69F00"), rgb("#56B4E9"), rgb("#009E73"), rgb("#F0E442"), rgb("#0072B2"), rgb("#D55E00"), rgb("#CC79A7")),
  ),
)

#let theme(mode: "light", body) = {
  let c = theme-colors.at(mode)
  set page(fill: c.paper)
  set text(font: ("Source Sans 3", "Libertinus Serif"), size: 12pt, weight: "regular", fill: c.body)
  set par(leading: 0.8em, spacing: 0.8em + 9pt)
  show par: set text(font: ("Source Sans 3", "Libertinus Serif"), size: 12pt, weight: "regular", fill: c.paragraph)
  show heading.where(level: 1): set text(font: ("Source Sans 3", "Libertinus Serif"), size: 21pt, weight: "regular", fill: c.heading-1)
  show heading.where(level: 1): set par(leading: 0.55em)
  show heading.where(level: 2): set text(size: 17.652pt, weight: "bold")
  show heading.where(level: 3): set text(size: 14.82pt, weight: "bold")
  show heading.where(level: 4): set text(size: 14.82pt, weight: "bold")
  show heading.where(level: 5): set text(size: 14.82pt, weight: "bold")
  show heading.where(level: 6): set text(size: 12pt, weight: "bold")
  show link: set text(fill: c.link)
  show link: underline
  show raw: set text(font: ("DejaVu Sans Mono",))
  show raw.where(block: false): set text(font: ("DejaVu Sans Mono",), size: 10.56pt)
  show raw.where(block: false): it => box(fill: c.inline-code-fill, inset: (x: 2pt), outset: (y: 2pt), radius: 2pt, it)
  show line.where(length: 100%): set line(stroke: 0.5pt + c.thematic-break)
  set table(stroke: 0.5pt + c.table, fill: (_, y) => if y == 0 { c.table-header-row-fill })
  show table: set block(above: 0pt, below: 12pt)
  show table.cell.where(y: 0): set text(weight: "bold")
  show figure.where(kind: image): set block(above: 12pt, below: 12pt)
  show figure.where(kind: "md-diagram"): set block(above: 12pt, below: 12pt)
  show figure.where(kind: "md-math"): set block(above: 12pt, below: 12pt)
  show figure.caption: set text(size: 9.888pt, fill: c.figure-caption)
  show footnote.entry: set text(size: 9.888pt)
  set list(indent: 4.5pt, spacing: 3pt)
  set enum(indent: 4.5pt, spacing: 3pt)
  body
}
