# Palettes, harmonies, gradients and meshes

Swift-Color computes the colors. Swift-Styles stores them in a style and has the editors for them.

## In Style Studio

**Palettes** holds the colors of data series in charts and diagrams. A new palette starts from a harmony. Each color
has a value for light and dark. All colors can be replaced from another harmony or from one of Swift-Color's ten bundled
palettes; the name stays, so every role with the palette shows the new colors. Warnings name colors with less than
3:1 contrast with the page and colors that repeat. They don't stop a save.

**Surfaces** lists plain colors and gradients beside the tile patterns. A gradient of a theme has two colors and runs
from left to right. The number under each sample is the lowest contrast with the text color anywhere on it.

Palettes and backgrounds are assigned to a role under **Styles**, with the properties `palette` and `surface`.

## What an edit writes

```swift
var draft = StyleProjectDraft(sources: style.sources)
let colors = try ColorHarmony.triadic.swatches(base: "#0F666E", count: 6)
let palette = try draft.addPalette("Series", colors)
try draft.setRoleProperty(.palette, for: .diagram, to: .value(palette))
let quote = try draft.addFill("Quote", start: start, end: end)
try draft.setRoleProperty(.surface, for: .quote, to: .value(quote))
```

- Each new color is a DTCG `color` token below the name of its palette, such as `palette.series.1`. The light value goes
  to the base set, the dark value to the dark context.
- The palette or background is an entry in the resources. A style that lists its resources lists it as well, so it is
  part of the theme before a role uses it.
- Every call is one undo step. A refused call changes nothing.
- A removed color takes its token with it only when the token belongs to the palette and nothing else refers to it.
- A palette or background that a style uses can't be removed.
- A palette has 2 to 16 colors, a style 8 palettes and 24 backgrounds.

`PaletteStudio(sources)` reads both lists with their resolved colors.

## Harmonies

`ColorHarmony` turns the hue in OKLCh with `ColorGeneration`: monochromatic, analogous (30° to each side),
complementary, split complementary, triadic and square. The base color is the first one and stays exactly as given. When
a harmony has fewer hues than the palette has colors, the next rounds repeat them lighter and darker in turn. The dark
value keeps the hue and moves the lightness into the upper half. A color outside sRGB loses chroma until it fits. A gray
has no hue; only monochromatic accepts one.

A program that turned hues in HSL before gets other colors from the same base color. Stored colors don't change.

## Editors for other windows

| View | Value | For |
|---|---|---|
| `HarmonyPicker` | `[StudioSwatch]` | base color, harmony, number of colors, preview, then a button |
| `PaletteStrip` | `[StudioSwatch]` | the colors side by side |
| `GradientEditor`, `GradientView` | `StudioGradient` | 2 to 6 colors, linear or radial |
| `MeshEditor`, `MeshView` | `StudioMesh` | a 3×3 mesh with nine colors |

```swift
MeshEditor($mesh, page: "#FFFFFF") { dragging in
    if dragging { history.append(mesh) }
}
```

The values are `Codable`, in `DocumentStyleTokens` and without SwiftUI. `validated()` says why a stored value isn't valid
and repairs nothing. `ColorPresets.bundled` offers Swift-Color's palettes, gradients and meshes as such values.

A theme has no field for a mesh or for more than two colors in a gradient, and the Word, OpenDocument, Typst and LaTeX
exports have none either. Style Studio therefore doesn't offer these two editors; an app keeps their values itself.

- `GradientEditor($gradient, preview: { MyGradient($0) }, onEditingChanged: { … })` lets the host draw the preview, for an
  app that draws the angle or the radius by rules of its own.
- `HarmonyPicker(counts: 2...12) { … }` limits the number of colors, for an app that adds colors of its own.
- In a mesh the corners are fixed and points on an edge move along it. A move that folds a cell is refused. Swift-Color's
  own presets only move the center.
- The radius of a radial gradient is a fraction of the box, as in Swift-Color's presets: the gradient is an ellipse when
  the box isn't square.
- Swift-Color's angular preset has no counterpart in `StudioGradient`.

## Checks

`swift test --filter DocumentStyleTokensTests` covers the harmonies, every bundled palette, the edits with undo for a
project and for a style file, the CSS of a gradient and the rules for stops and mesh points. On macOS, client 6 opens
both sections of Style Studio and the two editors, checks their names for assistive technology and writes a picture of
each.
