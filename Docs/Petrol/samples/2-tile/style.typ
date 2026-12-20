// Petrol draft · document/1 · typst · style 28c26eac91415052
#import "theme.typ": theme

#let paints = (
  light: (
    header-row: tiling(size: (9pt, 9pt), relative: "parent")[#image(bytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"12\" height=\"12\" viewBox=\"0 0 12 12\"><defs><pattern id=\"cell\" patternUnits=\"userSpaceOnUse\" width=\"12\" height=\"12\" patternTransform=\"translate(0 0)\"><rect width=\"12\" height=\"12\" fill=\"#f5f9f9\"/><polygon points=\"-13.2,-14.52 1.2,-0.12 1.2,2.52 -13.2,-11.88\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"-1.2,-14.52 13.2,-0.12 13.2,2.52 -1.2,-11.88\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"10.8,-14.52 25.2,-0.12 25.2,2.52 10.8,-11.88\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"-13.2,-2.52 1.2,11.88 1.2,14.52 -13.2,0.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"-1.2,-2.52 13.2,11.88 13.2,14.52 -1.2,0.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"10.8,-2.52 25.2,11.88 25.2,14.52 10.8,0.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"-13.2,9.48 1.2,23.88 1.2,26.52 -13.2,12.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"-1.2,9.48 13.2,23.88 13.2,26.52 -1.2,12.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/><polygon points=\"10.8,9.48 25.2,23.88 25.2,26.52 10.8,12.12\" fill-rule=\"evenodd\" fill=\"#c6d3d5\"/></pattern></defs><rect width=\"12\" height=\"12\" fill=\"url(#cell)\"/></svg>"), format: "svg", width: 9pt, height: 9pt)],
  ),
  dark: (
    header-row: tiling(size: (9pt, 9pt), relative: "parent")[#image(bytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"12\" height=\"12\" viewBox=\"0 0 12 12\"><defs><pattern id=\"cell\" patternUnits=\"userSpaceOnUse\" width=\"12\" height=\"12\" patternTransform=\"translate(0 0)\"><rect width=\"12\" height=\"12\" fill=\"#0b3c44\"/><polygon points=\"-13.2,-14.52 1.2,-0.12 1.2,2.52 -13.2,-11.88\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"-1.2,-14.52 13.2,-0.12 13.2,2.52 -1.2,-11.88\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"10.8,-14.52 25.2,-0.12 25.2,2.52 10.8,-11.88\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"-13.2,-2.52 1.2,11.88 1.2,14.52 -13.2,0.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"-1.2,-2.52 13.2,11.88 13.2,14.52 -1.2,0.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"10.8,-2.52 25.2,11.88 25.2,14.52 10.8,0.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"-13.2,9.48 1.2,23.88 1.2,26.52 -13.2,12.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"-1.2,9.48 13.2,23.88 13.2,26.52 -1.2,12.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/><polygon points=\"10.8,9.48 25.2,23.88 25.2,26.52 10.8,12.12\" fill-rule=\"evenodd\" fill=\"#3a6268\"/></pattern></defs><rect width=\"12\" height=\"12\" fill=\"url(#cell)\"/></svg>"), format: "svg", width: 9pt, height: 9pt)],
  ),
)

#let document-style(mode: "light", body) = {
  show: theme.with(mode: mode)
  show table: set block(above: 0.8em + 9pt)
  set table(stroke: (x, y) => (bottom: 0.5pt + (light: rgb("#0B3C44"), dark: rgb("#CFE7E9")).at(mode)))
  set table(fill: (_, y) => if y == 0 { paints.at(mode).header-row })
  body
}
