# Parts of a diagram

The role `diagram` sets a diagram as a whole: the font and ink of its labels, the background and the colors of data series. Eight more roles say what single parts do differently.

| Role | Part | Properties |
| --- | --- | --- |
| `diagram.node` | A shape that stands for a thing: a box, a class, a state | text, `surface`, `border`, `radius` |
| `diagram.edge` | A line or arrow between nodes | `border` |
| `diagram.edge-label` | The text on an edge | text, `surface` |
| `diagram.group` | A frame around several nodes | text, `surface`, `border`, `radius` |
| `diagram.note` | A remark beside the drawing | text, `surface`, `border`, `radius` |
| `diagram.title` | The title inside the diagram | text |
| `diagram.axis` | The axes of a chart: labels, lines and grid | text, `border` |
| `diagram.legend` | The legend | text, `surface`, `border`, `radius` |

Text stands for `font`, `foreground`, `size`, `weight` and `slant`.

```swift
ThemeRoleStyle(role: .diagramNode, surfaceRef: "surface/node", box: SemanticBoxBindings(
    border: .line(width: "scale/hairline", color: "color/accent", style: .solid),
    radius: .token("scale/corner")))
```

- A property that a part doesn't set follows the role `diagram`. The resolver fills in no default for a part.
- A part has one line. For an edge or an axis it is the line itself, for the others the border. All four sides must be the same; `ResolvedRoleBox.line` returns it. A style project uses the token `border`. A token for a single side is left out with the warning `property-not-allowed`.
- The names after the dot are those of `DiagramPart` in Swift-DiagramKit from 0.3.3 on. `DocumentStyleRole.diagramPart` returns them.

## Who applies them

The engine that draws the diagram does. `ThemeTarget.css` and `.typst` answer `external`, because a style sheet or a Typst module can't change a finished drawing. No engine reads the roles from a theme yet: the document engine has to turn them into a `DiagramStyle` first. How much of it then shows depends on the diagram language.

Two contracts are independent of these roles. The [diagram profile](DiagramProfile.md) styles charts drawn from data and has shape roles of its own. The caption below a diagram is the role `figure.caption`.

## Theme format 6

A theme that sets one of the roles needs format 6. All other themes keep their format, their `styleIdentity` and their output. Releases up to 0.2 can't read a theme with format 6.

`DocumentStyleRole` has eight new cases. A `switch` over it without `default` needs them.

## Limits

- Dashed and dotted lines are allowed in the theme, but `DiagramPartStyle` in Swift-DiagramKit has no line pattern yet.
- A gradient as `surface` has no counterpart there either.
- The contrast check compares a part's text with its own `surface`, or with the paper if it has none.
