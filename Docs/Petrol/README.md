# Petrol: the first path from token source to rendered output

This records the first end-to-end run of the document profile on public test data. The data is in
[`Examples/Petrol`](../../Examples/Petrol), the client in [`Clients/5-Petrol`](../../Clients/5-Petrol)
and the generated files in [`samples`](samples).

## What goes in

The project keeps four parts apart.

| Part | File | Content |
|---|---|---|
| a) DTCG source and modes | `petrol.resolver.json` | DTCG 2025.10 resolver document (`"version": "2025.10"`). Base set: `font.body` (Source Sans 3, 400, 16 px, line height 1.5), `font.heading.1` (24 px, 1.25), `space.paragraph` 8 px, `pattern.cell` 12 px. Modifier `mode` with `light` and `dark` contexts that swap `color.paper` and `color.ink`. |
| b) Resource bindings | `petrol.resources.json` | `sans.source` → Swift-Fonts `3bc747f`, `source-sans-3/regular`, face index 0, SHA-256 `08df2664…3ab6`, OFL-1.1. `surface.header` → Swift-Color Paint 0.1.1 `TIL-0001` (`dots.fine`), catalog geometry digest `cf120456…67b9`, cell `pattern.cell`, `background` → `color.paper`, `primary` → `color.ink`. |
| c) Reusable styles | `petrol.styles.json` `styles` | `reading` (typography, font, ink), `prose` (inherits `reading`, adds `space.paragraph` after), `headline` (inherits `reading`, `font.heading.1`), `headerBand` (surface). |
| d) Assignments and targets | `petrol.styles.json` `assignments`, `targets` | `body` → `reading`, `paragraph` → `prose`, `heading.1` → `headline`, `table.header-row` → `headerBand`. CSS 16 px per rem, Typst 0.75 pt per px. |

Theme resource IDs come from the explicit `resourceNames` table (`color.ink` → `color/ink`). No code derives them by replacing dots. Missing properties inherit, `null` removes, and a zero token is a value.

## Product graph and revisions

| Item | Revision |
|---|---|
| Swift-Styles base | PR #1 at `a2492e2` |
| Swift toolchain (Linux) | 6.4.2-RELEASE, x86_64, Ubuntu 24.04 |
| Swift-Color | 0.1.1 (`ecd3984`), products `ColorKit`, `Paint` |
| Swift-Typography, Swift-Fonts (fetched, `FontResolution` only) | `65d86b5`, `3c2d246` |
| Font file for rendering | Swift-Fonts `3bc747f`, `Sources/Fonts/Resources/Fonts/SourceSans3/SourceSans3-Regular.otf` |
| Typst | 0.15.1 (`9dfd3a08`) |
| Chromium | Playwright's bundled Chromium |

`DocumentStyleTokens` now depends on `ColorKit` and `Paint`. `DocumentStyles` still imports only Foundation. The Petrol client builds with default traits, so it compiles no Typography or font provider. In CI, a fresh default-trait resolution fetched only Swift-Color. Typography and Fonts are fetched only with `FontResolution`. A local `Package.resolved` left over from a trait build still lists them. [`Scripts/check-graph.py`](../../Scripts/check-graph.py) compares a fresh `Package.resolved` with these pins and lists what was fetched.

## Commands

```sh
swift test                                                     # 110 tests (100 before)
swift test --traits FontResolution --scratch-path .build-fr    # 118 tests (108 before)
swift test --package-path Clients/1-DocumentStyles             # 2
swift test --package-path Clients/2-TokenReader                # 3
swift test --package-path Clients/3-FontResolution             # 5
PROBE_ROOT_ENABLES_FONTRESOLUTION=1 swift test --package-path Clients/4-Mixed   # 2
swift test --package-path Clients/5-Petrol                     # 3
Scripts/render-petrol.sh <out> <Swift-Fonts checkout at 3bc747f>   # needs typst, pdffonts, node + playwright
```

Run the trait build in its own scratch path. After a `FontResolution` build, `.build` keeps `Typography.swiftmodule`. Then `#if canImport(Typography)` in `FontBindingTests` turns true in the default build, and compilation fails on the missing C modules.

## What the run shows

[`samples/summary.json`](samples/summary.json) lists the client's 15 checks, and [`samples/compare.txt`](samples/compare.txt) lists 78 render comparisons. All pass.

| Step | Change | Effect |
|---|---|---|
| `0-original` | none | Body 1 rem = 16 px = 12 pt, heading 1 1.5 rem = 24 px = 18 pt, paragraph space 0.5 rem = 8 px = 6 pt |
| `1-edited` | `font.heading.1` 24 → 28 px, dark `color.ink` → `#CFE7E9`, `space.paragraph` 8 → 12 px | Heading 1.75 rem = 28 px = 21 pt; paragraph space 0.75 rem = 12 px = 9 pt; dark text and the dark tile's primary channel are `#CFE7E9`; the light paint key is unchanged |
| `2-tile` | `surface.header` → `TIL-0007` `stripes.diagonal` | The resolved roles and the text key stay the same, and both paint keys change |

After both saves the client reopens project A from disk with no network and gets the same output. It also checks these cases:

- A stale draft that tries to save over revision 2 is refused with `revisionConflict`.
- Taking back all four edits restores the original sources and the original style identity.
- Document B was never edited and still compiles to the original output.
- The three example files are byte-identical after the run.

### Three stages per font use

- **Requested:** the protocol's `fonts[].requested`, which is the selector, family name and size in pt.
- **Resolved:** `fonts[].bound`, which is the provider revision, face, index, file and SHA-256. The client hashes the provider file before using it. `verified.state` is `exact` only when the bytes match. With wrong bytes or no provider checkout, a strict export is refused before anything is written (`Clients/5-Petrol` tests).
- **Loaded:** Chromium reports the `Source Sans 3` face as `loaded`, and its computed sizes, spacing, colors and header background match the protocol. Typst embedded `SourceSans3-Regular` and no other face in all six PDFs ([`loaded-typst.txt`](samples/loaded-typst.txt)).

A family name alone is not evidence. A face with the right name and other bytes leaves the request unverifiable (`familyNameAloneProvesNoFace`).

### Output samples

| | Typst (PNG from the PDF) | Chromium |
|---|---|---|
| 0 light | ![](samples/0-original/sample-light.png) | ![](samples/0-original/light-chromium.png) |
| 1 dark | ![](samples/1-edited/sample-dark.png) | ![](samples/1-edited/dark-chromium.png) |
| 2 light | ![](samples/2-tile/sample-light.png) | ![](samples/2-tile/light-chromium.png) |

## Diagnostics found by rendering

These come from the real output, not from synthetic cases. Each step has a `diagnostics.txt`.

1. **Typst paragraph gap.** `TypstThemeProjector` writes the CSS margin as `par.spacing`. In Typst that value replaces the leading, so paragraphs had no visible gap. Tables had `above: 0pt`, which let the table rule cross the descenders. `style.typ` now sets `leading + margin` (`0.8em + 6pt`), and the run emits the note `paragraph-gap-corrected`. The shared projector is unchanged because its output feeds existing consumers. Fix it there separately.
2. **Weights without a face.** Only Regular is bound. Headings 2–6, `strong` and the table header cell ask for 700. Chromium synthesizes bold and Typst uses Regular, so the targets differ (`face-weight-missing`). Before export, bind the needed faces or set the weights explicitly.
3. **Text over a tile.** Both tiles paint their primary channel in the ink color, so header text reaches 1:1 contrast on that channel (`tile-low-contrast`). This is a design finding for the header style.
4. **Code font.** DocumentStyles defaults code to Menlo, which is not verified here, so Typst falls back (`fontFallback`, `font-family-unavailable`).
5. **Table rules.** Typst draws cell strokes and the CSS projector draws only row borders. This parity gap is in DocumentStyles and has no diagnostic yet.
6. **Tile limits.** Rotation is reported as unsupported for both targets (`tile-rotation-unsupported`). Tiles are drawn only on `table.header-row` in Typst and on table, code and quote selectors in CSS. Other roles get the background color and a diagnostic. Typst uses `relative: "parent"` for one origin across the row. Chromium positions the row background per row.

## Not checked

- **Native output on Apple.** The macOS CI job builds the package, including `DocumentStylesUI` and `FontLibraryUI`, and runs the tests. Nothing renders the theme in a native text view yet, and no Xcode project or iOS/visionOS destination is built.
- **DTCG schema.** The official schema could not be fetched from this environment. The `dtcg-schema` CI job validates the Petrol resolver document against `designtokens.org/schemas/2025.10/resolver.json`. Source-only token files and the legacy profile are not schema-checked yet.
- **Not covered yet:**
  - The private Atlas example (`docs/styles/beispiel`) was not reachable.
  - The TypstDocs mapping (`TypstDesignTokens.swift`) was not available as a reference.
  - Mesh, gradients and 20/44-role migration were not exercised.
  - The Petrol-v3 personal case was not exercised.
  - Studios, Font Studio catalog states, glyph paths, illustrations, stickers and archives are open work.
- **Save is not fully atomic.** It writes a complete new folder, moves the old one aside and moves the new one in. A crash between the two moves leaves the previous version under a `.previous-…` name next to the project.
- **Key order is not preserved.** JSON edits keep unknown fields and metadata, but saving sorts keys.

## Rollback

All additions are new files plus four small source changes:

- `DTCGResolver` accepts `$description`, `$extensions`, `$deprecated` and the optional color `hex`, and adds `profile()` and `resolveStrict`.
- `SHA256Digest` is `package`-visible.
- `DocumentStyleTokens` depends on Paint and ColorKit.
- `Package.swift` declares that dependency.

Existing APIs, stored themes, `styleIdentity` and the 120 golden lines are unchanged. Reverting the commit restores the bootstrap state. No consumer, tag or pin was changed.
