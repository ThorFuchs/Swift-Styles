# Release preparation

State of the first release candidate on `main` (issue #2) and what tagging it still needs. Nothing here
tags, publishes or changes another repository.

**0.12.0**: [release notes](Releases/0.12.0.md) with a preview of its own for a host of the gradient editor.

**0.11.0**: [release notes](Releases/0.11.0.md) with font files for styles that name only a family.

**0.10.1**: [release notes](Releases/0.10.1.md) with the font library window inside narrow windows.

**0.10.0**: [release notes](Releases/0.10.0.md) with favorites, collections and a library window for fonts, and fixes in the studios.

**0.9.0**: [release notes](Releases/0.9.0.md) with palettes, harmonies, gradients and a mesh editor.

**0.8.1**: [release notes](Releases/0.8.1.md) with fixes for Style Studio on small screens and with style files.

**0.8.0**: [release notes](Releases/0.8.0.md) with styles in one file and templates for Word and OpenDocument.

**0.7.0**: [release notes](Releases/0.7.0.md) with eight categories and number scales for the rounded diagram profile.

**0.6.1**: [release notes](Releases/0.6.1.md) with the color of the line above footnotes in Typst.

**0.6.0**: [release notes](Releases/0.6.0.md) with landscape pages in a document, an index in columns and bleed.

**0.5.0**: [release notes](Releases/0.5.0.md) with roles for the title block and the table of contents.

**0.4.0**: [release notes](Releases/0.4.0.md) with roles for the words of a code block.

**0.3.3**: [release notes](Releases/0.3.3.md) with themes as styles for Word and OpenDocument.

**0.3.2**: [release notes](Releases/0.3.2.md) with a fix: 0.3.1 doesn't build with Swift 6.3.

**0.3.1**: [release notes](Releases/0.3.1.md) with themes as a LaTeX package.

**0.3.0**: [release notes](Releases/0.3.0.md) with roles for the parts of a diagram and page styles in Word and
OpenDocument files.

**0.2.1**: [release notes](Releases/0.2.1.md) with e-book styles, page styles in LaTeX and CSS,
a rounded diagram profile and a wider Swift-Typography range. From this release on,
merging a change of `VERSION` publishes: `.github/workflows/release.yml` tags the merge commit.

**0.2.0**: [release notes](Releases/0.2.0.md) with chart scales, page styles, boxes and single font packs on demand.

**0.1.1** (issue #7): [release notes](Releases/0.1.1.md) with the opt-in [diagram profile](DiagramProfile.md). A fresh
`FontResolution` graph now resolves Swift-Typography 0.3.2 (`6cbd07b`) inside the unchanged range, and
`Scripts/check-graph.py` expects it. The rest of this file records the 0.1.0 candidate.

## Proposal

- **Version:** `0.1.0`, the first tag. The API is new in this package and still moves with its consumers,
  so it stays below 1.0; consumers should depend on `.upToNextMinor(from: "0.1.0")`.
- **Candidate:** the commit named in the pull request for issue #2 and in its CI runs. Tag only that commit
  after the Linux and macOS jobs are green on it.
- **Toolchains:** the manifest needs Swift tools 6.1 (package traits). The default graph (Swift-Color 0.2.0,
  tools 6.0) builds with Swift 6.1 or newer. `FontResolution` adds swift-crypto 5.x and swift-asn1, whose
  manifests need tools 6.2, so the opt-in graph needs Swift 6.2 or newer. Tested: Swift 6.4.2 on Linux
  (Ubuntu 24.04) and Xcode's Swift 6.3.3 on macOS 26. Linux needs pkg-config, HarfBuzz and FreeType headers
  for `FontResolution` only.

## Products and boundaries

| Product | Depends on | Boundary |
| --- | --- | --- |
| `DocumentStyles` | Foundation | Themes, roles, overrides, CSS and Typst projections. No tokens, fonts or UI. |
| `DesignTokensCore` | Swift-Color (`ColorKit`, `Paint`) | One strict DTCG 2025.10 resolver. Bundled inputs: X07B (legacy), CT-D01, the Graphics-Design foundation scale; concrete colours come from Swift-Color's catalogue. |
| `DocumentStyleTokens` | the two above, Swift-Color | The only place that maps token paths to document roles; style projects, studios' portable models, Surface and Glyph surfaces, Petrol pipeline. |
| `DesignTokens` | `DesignTokensCore`; Swift-Typography with trait `FontResolution` | Compatibility facade (`Theme`, `TokenValue.font`, `FontBindings`). Without the trait it compiles no Typography. |
| `DocumentMedia` | `DocumentStyles` (digest only) | Optional media providers, contract v1 ([DocumentMedia.md](DocumentMedia.md)). A pure model client links no media. |
| `FontLibrary` | Foundation | Personal font library and optional Google Fonts operations. |
| `DocumentStylesUI`, `FontLibraryUI` | Apple only | Studio windows on the portable models. |

The default build fetches only Swift-Color (`from: "0.2.0"`, resolved 0.2.1 `26a8b4b`). `FontResolution` adds
Swift-Typography (`"0.3.1"..<"0.4.0"`, since 0.2.1 `from: "0.3.1"`, resolved 0.3.1 `3e729f8`) and, through it, Swift-Fonts (resolved 0.3.1
`d08145f`), swift-crypto and swift-asn1. No dependency is pinned to an exact version or revision.
`Scripts/check-graph.py` compares a fresh resolution with these tag commits in CI and prints the resolved
pins, the fetched repositories and the compiled modules per package as separate lists.

## Integration example

A host that renders with its own Typography 0.3.x and enables the facade gets one Typography and one Fonts:

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "DiagramHost",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", .upToNextMinor(from: "0.1.0"),
                 traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.1"..<"0.4.0"),
    ],
    targets: [.executableTarget(name: "DiagramHost", dependencies: [
        .product(name: "DesignTokens", package: "Swift-Styles"),
        .product(name: "Typography", package: "Swift-Typography"),
    ])]
)
```

```swift
import DesignTokens
import Typography

let theme = try DTCGResolver.typographyCandidate().resolve()
let faces = try theme.resolveTypography(bindings: FontBindings.candidate(), resolver: FaceResolver.bundled())
// font.body → source-sans-3/regular, font.code → cascadia-mono/regular, …
```

Client 4 checks this graph in CI (a root with a direct Typography 0.3.x requirement and the trait on), and
the same example, with Swift-Styles as a path dependency and an empty scratch path, resolved Color 0.2.0, Typography 0.3.1, Fonts 0.3.1,
swift-crypto 5.4.0 and swift-asn1 1.8.1. A host that needs no fonts leaves the trait off and imports
`DesignTokensCore`, `DocumentStyles` or `DocumentStyleTokens`; its graph holds only Swift-Color.

## Checks

```sh
swift test                                                              # 180 tests (Linux)
python3 Scripts/check-graph.py . default                                # only Swift-Color
swift test --traits FontResolution --scratch-path .build-fontresolution # 188 tests (Linux)
python3 Scripts/check-graph.py . fontresolution .build-fontresolution   # one Color, Typography, Fonts
```

- Linux (Swift 6.4.2): package tests in both trait configurations, both graph checks, Swift-DesignTokens
  0.3.0 against the facade (`Scripts/compare-designtokens.sh`), clients 1–5, client 4's graph, client 7
  (nine glyph checks), client 8 (18 font pack checks), client 9 with `Scripts/check-foundation.py`, the two
  external DocumentMedia clients (`Scripts/check-media-clients.sh`), the foundation source comparison, and
  the Petrol render in Chromium and Typst with `Scripts/compare-petrol.py`.
- macOS 26 (Xcode Swift 6.3.3): all products including the UI, the Petrol client, client 8, native Core
  Text output with `Scripts/check-native.py`, and client 6 (two studio windows, keys, accessibility).
- DTCG 2025.10 schema validation of the Petrol resolver.
- Not run: iOS and visionOS (the package declares them; no simulator job exists), and clients 1–4, 7 and 9 on
  macOS. Client 6 runs on macOS only.

## Clients

| Client | Shows |
| --- | --- |
| 1-DocumentStyles | Styles alone, no tokens or fonts. |
| 2-TokenReader | Portable tokens without a font provider. |
| 3-FontResolution | The compatibility facade with exact faces. |
| 4-Mixed | A graph that enables the trait from the root and requires Typography 0.3.x directly. |
| 5-Petrol | DTCG source to CSS, Typst and native output, offline. |
| 6-StudioUI | Apple studio windows (macOS CI). |
| 7-Glyphs | Real shaping filled with a Paint surface. |
| 8-FontPacks | Opt-in Sans pack from Fonts 0.3.1 with Typography 0.3.1; revision evidence from its own resolution; `sans.rounded`. |
| 9-Foundation | The foundation with Swift-Color's catalogue, compared path by path with Graphics-Design. |
| 11-PageStyle | The built-in page styles for Typst, LaTeX, WeasyPrint and Chromium; `Scripts/check-page-style.sh` measures the pages. |
| 12-ChartScales | Chart scale colours, with and without `FontResolution`; `Scripts/check-chart-scales.sh` compares them with the recorded values. |
| 14-LaTeXTheme | A theme as a LaTeX package; `Scripts/check-latex-theme.sh` checks text, fonts and colors of the pages. |
| 15-OfficeTheme | A theme as Word and OpenDocument styles; `Scripts/check-office-theme.sh` compares the pages with the same sample in HTML. |

## Migration notes for consumers

- `Swift-DocStudio` users: the products `DocumentStyles`, `DocumentStylesUI`, `FontLibrary` and
  `FontLibraryUI` keep their names. Switch the package in one step: a graph with both packages has two
  modules of the same name and does not resolve.
- `Swift-DesignTokens` 0.3.0 users: the `DesignTokens` module keeps its name and API with trait
  `FontResolution`. All 141 public 0.3.0 symbols are present with the same declarations, the eleven 0.3.0
  tests (X07B, CT-D01 sidecar JSON, exact faces, typed errors, theme lookup) pass unchanged against the
  facade, and the four bundled JSON resources are byte-identical. The facade adds 40 symbols
  (`PortableTheme`, `PortableTokenValue`, `DTCGResolver.Profile`, strict and portable resolution, the
  foundation). Without the trait use `DesignTokensCore` and `PortableTheme`. Switch in one step: both
  packages offer a module named `DesignTokens`, so a graph with both does not build. Both require Typography
  0.3.x, so the switch needs no Typography move.
- Typst paragraph spacing now equals the CSS output (`leading + after`); DocStudio wrote `after` only.
  The same theme gives larger paragraph gaps in Typst.
- Fonts in optional packs (for example IBM Plex Sans in the Sans pack, UnifrakturMaguntia in the
  Blackletter pack) report `packNotLinked` until the host links the pack. They are never replaced by
  another face.
- From Swift-Fonts 0.3.1 on, `sans.rounded` is Comfortaa; Quicksand is no longer in the catalogue. A new
  selection gets Comfortaa. A stored Quicksand binding reopens with its own bytes where the host still has
  them (an earlier pack, or a file the person installs), and otherwise reports `notInCatalog` with the
  binding unchanged (`FontStudio.reopen`). Replacing it is an explicit edit.
- Font Studio's provider revision: read it from the host's resolution
  (`FontStudio(projection:packageResolved:)`) and check it with `checkEvidence(resolvedRevision:)` instead
  of passing a literal. `FontCatalogProjection` records `sha256` of the bytes it was read from and
  `sourceCommit`.
- The facade's Typography requirement moved from 0.2.x to `"0.3.1"..<"0.4.0"`. Hosts that pin Typography
  0.2.x or a bare revision must move to 0.3.x when they take this release.
- `MediaAvailability` has new cases; a tampered file reports `digestMismatch` instead of `fileUnverified`.
- The Graphics-Design foundation is available as `DTCGResolver.foundationWithColorCatalog()` (all 414
  paths, light and dark), or `foundation(colors:)` with another colour source. Paths are unchanged.
- `StyleThemeDTCG.export(_:)` writes any `StyleTheme` as a DTCG 2025.10 resolver document (light and dark
  through a `mode` modifier, rem kept as rem); `import(_:)` reads it back equal to the original. All six
  built-in themes and four reader presets are tested both ways.

## Tested state of adjacent packages

| Package | Revision | Result |
| --- | --- | --- |
| Swift-Color | 0.2.0 `e2a41dd` | Default graph; foundation and paint. |
| Swift-Typography | 0.3.1 `3e729f8` | `FontResolution`, clients 3, 4, 7, 8. |
| Swift-Fonts | 0.3.1 `d08145f` | Through Typography; client 8 links its Sans pack directly. |
| Swift-DesignTokens | 0.3.0 `711128d` | Its eleven tests pass against the facade; built separately. |
| Swift-Illustrations | `727c3d3`, `Clients/3-DocumentMedia` | 12 tests pass with Swift-Styles redirected to the candidate (the client pins `18fa8ce`). |
| Swift-Stickers | `66deac6`, `Clients/DocumentMediaClient` | 11 checks pass with Swift-Styles redirected to the candidate (the client pins `44bff36`). |

The two media clients keep their own pins; moving them to the tag is their repositories' change. Since
contract v1 (`18fa8ce`, the Illustrations pin) DocumentMedia only gained `MediaPicker`. The Stickers pin
`44bff36` predates contract v1; its client passes against the candidate unchanged.
A later DiagramKit switch from Swift-DesignTokens to this facade can start from the tested state above:
Typography 0.3.1, Fonts 0.3.1 and the facade with `FontResolution`, as in the integration example.

## Open limits

1. **Native output** draws text runs only; tables and tile surfaces are reported as not drawn. Variable
   faces are verified and resolved (client 8) but not rendered natively.
2. **DTCG reader:** `fontFamily` stacks are refused: a portable family is one display name, and faces come
   from explicit font bindings. `rem` needs an explicit base (`pxPerRem`).
3. **StyleTheme scale kinds (decided: format stays):** radius, stroke and marker are not theme scale kinds,
   and spacing must be above zero, so 23 of the 37 foundation dimensions stay DTCG-only.
   `DocumentStyleTokenMap.notCarried(_:)` lists them, `typography.code` (14 px, not bent onto `scale/body`)
   and everything else a legacy `StyleTheme` export loses.
4. **Graphics-Design** still keeps a duplicate of the 58-pattern catalogue, byte-identical to Swift-Color's.
5. **Platforms:** iOS and visionOS are declared but not built in CI.

Done since the bootstrap: Swift-Color 0.2.0 colours (all 414 foundation paths in light and dark, ten
semantic roles differ in dark, text contrast at least 4.5:1), foundation dark mode, the Typography 0.3.x and
Fonts 0.3.1 graph, and media provider packages in Swift-Stickers and Swift-Illustrations.
