# What each target supports

A role permits a set of properties. Not every target can write all of them, and a value that a theme sets must not disappear without a word. `ThemeTarget` answers the question for each pair of role and property:

```swift
ThemeTarget.typst.support(for: .alignment, of: .listItem)
// .unsupported("The Typst module doesn't align this role.")

for loss in resolvedTheme.losses(in: .typst) {
    print(loss.role.rawValue, loss.property.rawValue, loss.reason)
}
```

| Answer | Meaning | Reported by `losses(in:)` |
| --- | --- | --- |
| `applied` | The style sheet or module carries the value. | no |
| `external` | Another part of the pipeline takes the value: the page, the module of the page style, or the renderer of a diagram. | no |
| `unsupported` | The projector drops the value. | yes, if the theme sets it |

Defaults that the resolver fills in are never reported. `ResolvedTheme.assignedProperties` lists what the theme and the document's changes set.

A compiled style project turns each loss into the warning `property-not-supported` of its target, with `role.property` as the subject. The Style Studio preview shows it with the other findings. A warning doesn't stop a strict export.

## Current state

| Target | Applied | External | Unsupported |
| --- | --- | --- | --- |
| CSS | 353 | 70 | 3 |
| Typst | 321 | 75 | 30 |
| LaTeX | 332 | 75 | 19 |
| Word (`docx`) | 336 | 75 | 15 |
| OpenDocument (`odt`) | 336 | 75 | 15 |

`ThemeTargetSupportTests` sets all 426 permitted properties one at a time, compares the generated output with the output without the property and requires the table to agree. A projector that gains a rule therefore fails the test until its entry changes. When you add a target, add its answers to `ThemeTargetSupport.swift` and its output to that test.

Header, footer, page number and watermark account for 20 of these properties. The Typst module, the style sheet, the LaTeX package and the Word and OpenDocument parts of the [page style](PageStyle.md) write them, and a second test checks that each one reaches them. What a program for CSS pages can't show is in `CSSPageStyleSheet.losses`.

The [parts of a diagram](DiagramParts.md) account for 50. The engine that draws the diagram applies them.

The [words of a code block](CodeRoles.md) account for 15. They show where the document writer marks the words; Typst finds them itself.

[Title block and table of contents](TitleAndContents.md) account for 53.

## Limits

- The test compares generated source, not rendered pages. A rule also needs matching markup from the document writer. That is described in [Typst elements](TypstElements.md), [LaTeX elements](LaTeXElements.md) and [Word and OpenDocument](OfficeElements.md).
- It sets one value per property. A target that accepts some values of a property and not others counts as `applied`.
- LaTeX shows the first color of a gradient behind table rows and cells. The table counts these surfaces as `applied`.
- Word and OpenDocument show the color in the middle of a gradient and no medium weight. The table counts these properties as `applied`.
- `theme.typ` is covered. The wrapper `style.typ` of the document profile sets the space above tables and the table rules itself.
- Native views and the diagram renderers have their own projectors in other packages and aren't covered.

## Alert surfaces

The alert roles list `surface` among their properties, but validation used to reject it. It now accepts it, and the contrast check covers the alert's title and text. Earlier versions of this package refuse a stored theme that sets an alert surface.
