# Diagram profile `diagram-v1`

One theme, eight typography roles and one font binding per role, chosen by name. Available from Swift-Styles 0.1.1.

## What was missing

Swift-Styles 0.1.0 bundles two candidates that were made separately: the X07B theme with its style roles
(`DTCGResolver.candidate()`, `StyleBindings.candidate()`) and the CT-D01 theme with its font bindings
(`DTCGResolver.typographyCandidate()`, `FontBindings.candidate()`). Combining X07B's theme with CT-D01's
bindings leaves six of eight roles unbound, and the two bound roles draw Source Sans 3 while the theme
says Liberation Sans.

| Role (`component.<role>.typography`) | Before | `diagram-v1` |
|---|---|---|
| `axisLabel` | says Liberation Sans, resolves SourceSans3-Regular | Source Sans 3 → SourceSans3-Regular |
| `legendLabel` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |
| `nodeLabel` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |
| `edgeLabel` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |
| `dayLabel` | says Liberation Sans, resolves SourceSans3-Regular | Source Sans 3 → SourceSans3-Regular |
| `mapLabel` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |
| `swatchCaption` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |
| `chartTitle` | `unboundRole` | Source Sans 3 → SourceSans3-Regular |

The result is the same in the default context, `editorial` and `midnight`: 2 of 8 before, 8 of 8 after. All
24 rows with size, weight, face index and full digest: [before](DiagramProfile/roles-before.tsv),
[after](DiagramProfile/roles-after.tsv).

## Values

- Theme: X07B with one changed value, the family name. Colours, sizes, weights and contexts are equal, and a
  test compares every path. All eight roles are 16 CSS px (12 pt), weight 400, upright, letter spacing 0 and
  line height 1.25, as in X07B. A bolder chart title would be a design decision for a later version.
- Bindings: each role binds the selector `sans.source`, upright. The family name is a label. It is never
  used to look up a font.
- The older candidates, their files and their results are unchanged. Nothing selects the profile for an
  existing document.
- `diagram-v1` keeps its values. Other values become a new case of `DiagramProfile`.

## Use in a diagram host

```swift
// Package.swift, tools 6.1 or newer. FontResolution needs Swift 6.2 or newer, on Linux also pkg-config,
// HarfBuzz and FreeType headers.
.package(url: "https://github.com/ThorFuchs/Swift-Styles.git", .upToNextMinor(from: "0.1.1"),
         traits: ["FontResolution"]),
.package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.2"..<"0.4.0"),
```

```swift
import DesignTokens
import Typography

let profile = DiagramProfile.v1                       // store profile.rawValue, "diagram-v1"
let theme = try profile.resolver().resolve(context: ["theme": "midnight"])
let runs = try theme.resolveTypography(roles: profile.styleBindings().typographyRoles,
                                       bindings: profile.fontBindings(),
                                       resolver: FaceResolver.bundled())
for run in runs {
    run.role                 // component.axisLabel.typography, …
    run.request              // FaceRequest: selector, weight, slope, 16 cssPixel
    run.sizePoints           // 12, already converted: do not multiply by 0.75 again
    run.letterSpacingPoints  // from the token
    run.lineHeightPoints     // from the token, not from font metrics
    run.face.sha256          // with faceIndex and variation: the face to draw
}
```

Without the trait, `import DesignTokensCore` gives `profile.resolver().resolveStrict(context:)` and
`profile.styleBindings()`. That graph fetches only Swift-Color.

| Need | API |
|---|---|
| All required roles, or an error | `Theme.resolveTypography(roles:bindings:resolver:)` |
| One role | `Theme.resolveTypography(_:bindings:resolver:)` |
| Another weight or size for a role | Set a `TypographyStyle` for its path in `Theme.values`, and its label if the family changes |
| Italic or another family for a role | Replace its `FontBinding` in `FontBindings.bindings` |
| Outlines and shaping in the resolved face | `FaceResolver.outlineFace(_:)` with `run.request`, then `OutlineFace.shape` |
| Reopen a saved static face | `FaceResolver.outlineFace(_:sha256:faceIndex:weight:)` |

`resolveTypography(bindings:resolver:)` resolves whatever is bound and cannot notice a missing role. Use the
variant with `roles:` for a profile.

### What identifies a face

Save `sha256`, `faceIndex` and `variation` of the `ResolvedFace`. Variable faces share one digest across
weights. The selector says what was asked for and may name another file after a provider update:
`sans.rounded` was Quicksand up to Swift-Fonts 0.3.0 and is Comfortaa from 0.3.1 on. A saved face is
therefore reopened by its digest, never by its selector. Size, letter spacing, line height and OpenType features
are not part of `ResolvedFace`. A render key needs them too.

### Failures

Nothing falls back to another face, and a failed lookup leaves the stored binding as it is.

| Case | Error |
|---|---|
| Role without a binding | `TypographyResolutionError.unboundRole(role)` |
| Unknown selector or family ID, also a display name used as one | `.selection(role, .unknown(query))` |
| Family in a pack the host does not link | `.selection(role, .packNotLinked(familyID:pack:))` |
| No face with that weight and slope | `.selection(role, .unavailableStyle(…))` |
| Saved digest or index not in the family | `GlyphGeometryError.identityNotInFamily` |
| Font bytes that do not match the digest | `SuppliedFaceError.hashMismatch` |
| Two spellings of one path in a binding file | `DecodingError` (0.1.0 stopped the process) |
| Unknown profile name | `DecodingError` when decoding, `nil` from `DiagramProfile(rawValue:)` |

## The rounded profile `diagram-rounded-v1`

`DiagramProfile.rounded` looks like charts in Apple's apps: rounded marks, small gaps, a light gradient, white or near
black behind them. It has every role, token and context of `diagram-v1`, so a host switches by changing the profile
name. `diagram-v1` stays the classic style. Nothing moves a stored document to the new profile.

| | `diagram-v1` | `diagram-rounded-v1` |
|---|---|---|
| Categories, `editorial` (light) | green, blue, brown | `#0088FF`, `#34C759`, `#FF8D28` |
| Categories, `midnight` (dark) | the same hues, lighter | `#0091FF`, `#30D158`, `#FF9230` |
| Categories 4 to 8 | none | purple, red, teal, yellow, brown, see [the rounded scales](ChartScales.md#the-rounded-scales-chart-scales-rounded-v1) |
| Background | `#F7F2E8`, `#222D36` | `#FFFFFF`, `#1C1C1E` |
| Font | Source Sans 3 | Inter, in the Sans pack of Swift-Fonts |
| Shape | plain | see below |

The colours are the blue, green and orange of the
[Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/color), read on 2026-12-23.
They are fixed values here, so a document looks the same everywhere and does not follow later changes of the system.

`StyleBindings.shape(in:)` reads the shape. A profile without shape roles gives `DiagramShape.plain`.

| Role | Value | Use |
|---|---|---|
| `markRadius` | 8 px | corners of bars, cells, sectors and swatches |
| `markGap` | 2.5 px | between marks that touch |
| `markGradient` | 0.24 | mix with white at the upper end, `DiagramShape.gradientStart(for:)` |
| `nodeRadius` | 14 px | corners of graph nodes |
| `nodeBorderWidth` | 0 px | no border |
| `nodeFill` | `#E0F1FF`, `#16344D` | fill of graph nodes |
| `markLabelColor` | `#FFFFFF` | words on a filled mark, `StyleBindings.markLabelColor(on:in:)`, from 0.7.0 |
| `markLabelContrast` | 3 | the least contrast for it; below, the stronger of text colour and background |

Two rules protect data. A colour that stands for a number, as in a heatmap, never gets the gradient. A mark keeps its
ends on its values, whatever the corners look like.

**Words on marks.** Words are white on blue, purple, red and brown, as in Apple's charts, and dark on green, orange, teal and
yellow, where white has 2.31 or less. Three to one is the usual limit for large or bold words, so set small ones
at least semibold. A theme that wants more sets `component.markLabel.minimumContrast` to 4.5.

**Contrast.** Green and orange reach only 2.22 and 2.30 against white, below the 3:1 of `diagram-v1`. That is a
deliberate exception for this profile. Tell categories apart by a label, shape or line pattern as well. Blue has 3.52,
and all three have at least 5.26 on the dark background. Text, reference marks and guide lines keep the usual limits.

**Font.** Without the Sans pack every role fails with `packNotLinked(familyID: "inter", pack: "sans")`. San Francisco is
not used, because it is only available on Apple's platforms.

`chart-scales-v1` accepts both profiles, `chart-scales-rounded-v1` has the eight categories and Apple's blue scale for this one. `DiagramProfile` has the new case `rounded`, so a `switch` over all cases in a host needs it.

## Reference faces

Resolved with Swift-Typography 0.3.2 and Swift-Fonts 0.3.2. The client reads each file, hashes it and
shapes `Office AV 0123` with it.

| Selector | Weight, slope | CSS px → pt | PostScript name | SHA-256, index 0 |
|---|---|---|---|---|
| `sans.source` | 400 upright | 16 → 12 | SourceSans3-Regular | `08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6` |
| `sans.source` | 700 upright | 16 → 12 | SourceSans3-Bold | `7776ddb9f3eb58683e59f28d558d8896b768c2d0c80799fb3f1c56c54dfd98c9` |
| `sans.source` | 400 italic | 16 → 12 | SourceSans3-It | `430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462` |
| `mono.default` | 400 upright | 14 → 10.5 | CascadiaMono-Regular | `7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1` |

## Reproduce

```sh
swift test --filter DesignTokensCoreTests
swift test --traits FontResolution --scratch-path .build-fontresolution --filter DesignTokensCompatibilityTests
Scripts/check-diagram-profile.sh <work-dir>            # client 10 against this checkout
Scripts/check-diagram-profile.sh <work-dir> <commit>   # a copy of the client against GitHub
```

CI runs the package tests and the client on Linux and macOS and validates the theme against the official DTCG
2025.10 resolver schema.

## Limits

- This shows which face a role selects. It does not show which font a PDF or SVG contains. That
  needs a check of the exported file in the renderer.
- Passing weight, slope and face to the renderer, the cache key and embedding are the diagram host's work.
- Switching a diagram from Liberation Sans to Source Sans 3 changes text widths and can move line breaks. Offer it
  as a choice for existing diagrams.
- iOS and visionOS are declared but not built in CI.
