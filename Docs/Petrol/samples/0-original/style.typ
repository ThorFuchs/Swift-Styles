// Petrol draft · document/1 · typst · style a39dc1fa81e55b3c
#import "theme.typ": theme

#let paints = (
  light: (
    header-row: tiling(size: (9pt, 9pt), relative: "parent")[#image(bytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"12\" height=\"12\" viewBox=\"0 0 12 12\"><defs><pattern id=\"cell\" patternUnits=\"userSpaceOnUse\" width=\"12\" height=\"12\" patternTransform=\"translate(0 0)\"><rect width=\"12\" height=\"12\" fill=\"#f5f9f9\"/><circle cx=\"6\" cy=\"6\" r=\"0.66\" fill=\"#c6d3d5\"/></pattern></defs><rect width=\"12\" height=\"12\" fill=\"url(#cell)\"/></svg>"), format: "svg", width: 9pt, height: 9pt)],
  ),
  dark: (
    header-row: tiling(size: (9pt, 9pt), relative: "parent")[#image(bytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"12\" height=\"12\" viewBox=\"0 0 12 12\"><defs><pattern id=\"cell\" patternUnits=\"userSpaceOnUse\" width=\"12\" height=\"12\" patternTransform=\"translate(0 0)\"><rect width=\"12\" height=\"12\" fill=\"#0b3c44\"/><circle cx=\"6\" cy=\"6\" r=\"0.66\" fill=\"#3a6268\"/></pattern></defs><rect width=\"12\" height=\"12\" fill=\"url(#cell)\"/></svg>"), format: "svg", width: 9pt, height: 9pt)],
  ),
)

#let document-style(mode: "light", body) = {
  show: theme.with(mode: mode)
  show table: set block(above: 0.8em + 6pt)
  set table(stroke: (x, y) => (bottom: 0.5pt + (light: rgb("#0B3C44"), dark: rgb("#F5F9F9")).at(mode)))
  set table(fill: (_, y) => if y == 0 { paints.at(mode).header-row })
  body
}
