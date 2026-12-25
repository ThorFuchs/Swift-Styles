# Padding, borders and rounded corners

A role that stands as a box can set the space inside it, a line on each side and the radius of its corners. The values name resources of the theme, like all others.

```swift
ThemeRoleStyle(role: .quote, surfaceRef: "surface/quote", box: SemanticBoxBindings(
    paddingBlock: .token("scale/spacing-2"), paddingInline: .token("scale/spacing-3"),
    borderStart: .line(width: "scale/bar", color: "color/accent", style: .solid),
    radius: .zero))
```

| Property | Roles | CSS | Typst |
| --- | --- | --- | --- |
| `padding` | boxes, header and body cells of tables | `padding-block`, `padding-inline` | `inset`; `outset` above and below inline code |
| `border` | boxes | `border-block-start` and the other three sides | `stroke` |
| `radius` | boxes | `border-radius` | `radius` |

Boxes are quotes, code blocks, inline code, images, display math, diagrams, alerts and the two placeholders (`DocumentStyleRole.permitsBox`).

- Widths, padding and radius use scale steps of the kind `spacing`. `.zero` is a value: no space, no line, square corners.
- A side that the theme doesn't set keeps the default of the target. In CSS that is the host's style sheet. In Typst it is the module's own padding and corners, and no line.
- Start and end follow the writing direction in CSS. The Typst module writes left and right.
- A document's overrides change one side or one padding and keep the rest.

[Parts of a diagram](DiagramParts.md) have a border and corners too, but no padding, and all four sides of the border must agree.

## In a style project

A `StyleDefinition` names tokens: `paddingBlock`, `paddingInline` and `radius` a `dimension`, `border`, `borderTop`, `borderEnd`, `borderBottom` and `borderStart` a DTCG `border` token.

```json
"bar": { "$type": "border", "$value": { "color": "{color.accent}", "width": { "value": 4, "unit": "px" }, "style": "solid" } }
```

`border` applies to every side that has no token of its own. A side's own token wins from any style in the chain, so a child that sets `border` doesn't replace its parent's `borderTop`; `"borderTop": null` does. Color may differ between light and dark, width and style may not. The line patterns are `solid`, `dashed` and `dotted`; the resolver refuses other keywords and dash arrays. Border colors must be opaque.

The Style Studio lists the properties for each role that permits them. It can't create border tokens yet.

## Theme format 5

A theme with a box needs format 5, like the page roles. All other themes keep their format, their `styleIdentity` and their output. No release reads format 5 yet, so the box adds no further version.

`DocumentStyleProperty`, `PortableTokenValue` and `TokenValue` have new cases. A `switch` over them without `default` needs these.

## Limits

- Typst has no rule for placeholders, so their boxes are reported as losses. Alerts get their box through the [document writer](TypstElements.md).
- Typst draws a line centered on the edge of the box, CSS inside it. With a wide bar the text of a quote therefore starts closer to it, by half of the bar's width.
- The box of a figure includes the caption in Typst and only the picture in CSS. Dash lengths differ.
- Tables have no outer border or radius, and cells no border: their lines come from the table's foreground.
- `spaceBefore` and `spaceAfter` of a style project take a token of zero length since 0.8.0.
- The SwiftUI theme editor and preview don't show boxes.
