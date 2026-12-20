// Petrol draft · document/1 · typst · style db63c07f41c5ef31
#import "theme.typ": theme

#let paints = (
  light: (
  ),
  dark: (
  ),
)

#let document-style(mode: "light", body) = {
  show: theme.with(mode: mode)
  show table: set block(above: 0.8em + 9pt)
  set table(stroke: (x, y) => (bottom: 0.5pt + (light: rgb("#0B3C44"), dark: rgb("#CFE7E9")).at(mode)))
  body
}
