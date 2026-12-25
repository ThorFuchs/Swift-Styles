# Chart scales `chart-scales-v1`

Colours for categories, sequential and diverging scales, missing values, grid lines and reference marks, chosen
by name. It extends [`diagram-v1`](DiagramProfile.md), whose values and stored selections do not change. Available
from Swift-Styles 0.2.0.

`ChartScaleProfile`, `ChartScaleBinding`, `ChartScales` and `ChartDomain` are in `DesignTokensCore`, without
SwiftUI, Charts or a font.

## Use

```swift
import DesignTokensCore

let scales = try ChartScaleProfile.v1.binding().scales(for: .v1, context: ["theme": "midnight"])
let colors = try scales.categorical(count: 3)
let domain = try ChartDomain.sequential(from: 0, to: 40)   // from the analysis
let color = try scales.color(12, on: domain)               // nil is the missing colour
let key = scales.identity                                  // for a cache or render key
```

A chart with categories only needs `categorical(count:)` and no domain.

## Roles

| Role | Source | Rule |
|---|---|---|
| categories | `semantic.color.accent`, `.secondary`, `.warm`, in this order | capacity 3; a fourth is `categoricalOverflow`, no colour repeats |
| sequential | palette `sequential.teal`, 5 members | light to dark from the lowest to the highest value, on every background |
| diverging | palette `diverging.blue-orange`, 7 members, centre at index 3 | blue below the centre, orange above |
| missing | `semantic.color.missing` | no observation |
| grid line | `component.edge.color` | lines at the ticks |
| guide line | `semantic.color.muted` | axis lines, spokes and whiskers |
| reference mark | `component.axisLabel.color` | a declared target or neutral value; draw it dashed as well |

The names are in `Sources/DesignTokensCore/TokenData/chart-scales-v1.json`. Between the members of a palette the
colour is a straight line in OKLab. [values.tsv](ChartScales/values.tsv) lists every resolved colour as 8-bit
sRGB: 3 categories, 5 sequential, 7 diverging, then missing, grid, guide and reference. The default context has
the colours of `editorial`. The palettes are the same in all contexts.

The binding also accepts `diagram-rounded-v1`, whose categories and background differ; its contrast is listed in
[the diagram profile](DiagramProfile.md#the-rounded-profile-diagram-rounded-v1). The measurements below are for `diagram-v1`.
Charts in the rounded profile should use [`chart-scales-rounded-v1`](#the-rounded-scales-chart-scales-rounded-v1) instead.

Values stay fixed. Other values become a new case of `ChartScaleProfile`.

## What the caller supplies

The domain, and for a diverging scale its centre: 0 for a change, 1 for a ratio, or another declared value.
The style never infers either of them. Both sides of the centre have the same extent.

| Input | Result |
|---|---|
| `nil` | the missing colour |
| 0 | a value like any other |
| a value outside the domain | `outOfDomain`, not the last colour |
| NaN or infinity | `invalidValue` |
| an empty, reversed or infinite range | `invalidDomain` |

An unknown binding, version, profile or context, a missing token, a missing palette, a palette of the wrong kind
and a palette with other members, direction or centre are errors too. Each has a failing fixture in
`Tests/DesignTokensCoreTests/ChartScalesTests.swift`.

## Measurements

[measurements.tsv](ChartScales/measurements.tsv) has every number. A test calculates them again.

- **Contrast** is the WCAG 2 ratio against `component.canvas.fill` of the context. Required: 3 for categories
  and guide lines, 4.5 for reference marks, 1.1 for grid lines and the missing colour, which are quiet on
  purpose. The lowest category has 4.42 on `editorial` and 8.41 on `midnight`.
- **Order** is lightness in OKLab, in steps of 0.01. It falls along the sequential scale and from the centre to
  both ends of the diverging scale.
- **Distance** is CIEDE2000 between the closest two colours. The three categories are at least 19.17 apart.
  The missing colour is more than 5 from every palette member.
- **Colour vision** is a simulation of complete protan, deutan and tritan deficiency (Machado, Oliveira and
  Fernandes 2009). The three categories keep 14.21 or more for protan and deutan.

## Limits

- For simulated tritan vision the closest two categories are only 4.65 apart on `editorial` and 4.03 on
  `midnight`. Categories therefore need a second mark such as a label, a shape or a line pattern.
- One end of the sequential scale is close to the background: the lowest value on `editorial` (1.05) and the
  highest on `midnight` (1.12). Cells need an outline.
- A simulation does not replace a look by people with a colour vision deficiency. The status of the binding stays
  `candidate-not-color-vision-qualified` until that has happened.

## The rounded scales `chart-scales-rounded-v1`

`ChartScaleProfile.rounded` belongs to `diagram-rounded-v1` and refuses other profiles. Available from Swift-Styles 0.7.0.
`ChartScaleProfile.recommended(for:)` names the scales made for a diagram profile. The roles for missing values and lines
are those of `chart-scales-v1`.

| Role | Light (`editorial`) | Dark (`midnight`) | Rule |
|---|---|---|---|
| 1 blue | `#0088FF` | `#0091FF` | |
| 2 green | `#34C759` | `#30D158` | |
| 3 orange | `#FF8D28` | `#FF9230` | |
| 4 purple | `#CB30E0` | `#DB34F2` | |
| 5 red | `#FF383C` | `#FF4245` | |
| 6 teal | `#00C3D0` | `#00D2E0` | |
| 7 yellow | `#FFCC00` | `#FFD600` | |
| 8 brown | `#AC7F5E` | `#B78A66` | a ninth is `categoricalOverflow` |
| sequential | `#D3E7FF` to `#0088FF` | `#080E21` to `#0091FF` | from quiet to strong, 11 members |
| diverging | `#0088FF`, `#FBFBFB`, `#C55300` | `#0091FF`, `#242426`, `#C55300` | blue below the centre, orange above, 11 members |

**What comes from Apple.** Swift Charts on macOS 26 gives the first seven categories these colours in this order and starts
again with blue at the eighth. It draws numbers on the blue scale above, also when they go from -5 to 5. Both were
measured on 2026-12-25 with a rendered chart in each appearance. The colours are the system colours of the
[Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/color).

**What does not.** An eighth series would repeat the first colour, so brown follows: of the remaining system colours it
stays furthest from the seven, also for simulated colour vision deficiencies. Swift Charts has no diverging scale.
`#C55300` is the orange of the guidelines for increased contrast. It is about as strong as the blue, the normal orange
is much lighter.

The colours are tokens of the profile, `semantic.color.category4` to `category8` and `semantic.scale`. A theme can replace them.

[rounded-values.tsv](ChartScales/rounded-values.tsv) and
[rounded-measurements.tsv](ChartScales/rounded-measurements.tsv) list every colour and number. What they mean for a chart:

- **Colour alone is not enough.** The closest two of eight categories are 18.27 (light) and 15.97 (dark) apart in CIEDE2000. For
  simulated deutan vision blue and purple are only about 4 apart, from the fourth category on. For tritan vision green and teal are
  about 6 apart. Label the marks directly or add shapes, line patterns and gaps.
- **Contrast on white is low** for green, orange, teal (2.16) and yellow (1.51). Avoid them for thin lines and never use them
  for words. On the dark background every category has at least 4.69.
- **The lowest number is quiet.** It is close to the background in both contexts, so cells need an outline.

## Reproduce

```sh
swift test --filter DesignTokensCoreTests
Scripts/check-chart-scales.sh <work-dir>            # client 12 against this checkout, portable and FontResolution
Scripts/check-chart-scales.sh <work-dir> <commit>   # a copy of the client against GitHub
```
