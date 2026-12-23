# Petrol: the first path from token source to rendered output

This records the first end-to-end run of the document profile on public test data. The data is in
[`Examples/Petrol`](../../Examples/Petrol), the client in [`Clients/5-Petrol`](../../Clients/5-Petrol)
and the generated files in [`samples`](samples).

## What goes in

The project keeps four parts apart.

| Part | File | Content |
|---|---|---|
| a) DTCG source and modes | `petrol.resolver.json` | DTCG 2025.10 resolver document (`"version": "2025.10"`). Base set: `font.body` (Source Sans 3, 400, 16 px, line height 1.5), `font.heading.1` (24 px, 1.25), `space.paragraph` 8 px, `pattern.cell` 12 px. Modifier `mode` with `light` and `dark` contexts that swap `color.paper` and `color.ink` and set `color.pattern` (`#C6D3D5` light, `#3A6268` dark, about 20 % ink over paper). |
| b) Resource bindings | `petrol.resources.json` | `sans.source` → Swift-Fonts `3bc747f`, `source-sans-3/regular` (400), face index 0, SHA-256 `08df2664…3ab6`, OFL-1.1, with alternates `sans.source.bold` → `source-sans-3/bold` (700, `SourceSans3-Bold`, `7776ddb9…98c9`) and `sans.source.italic` → `source-sans-3/italic` (400 italic, `430b9f0e…1462`). A role gets the face whose weight and style match it. `surface.header` → Swift-Color Paint 0.1.1 `TIL-0001` (`dots.fine`), catalog geometry digest `cf120456…67b9`, cell `pattern.cell`, `background` → `color.paper`, `primary` → `color.pattern`. Header text and pattern dots have separate colors. `catalogSHA256` `ac2f0f4f…` pins the exact catalog file bytes; `fallback` → `color.paper` is the explicit substitute color. |
| c) Reusable styles | `petrol.styles.json` `styles` | `reading` (typography, font, ink), `prose` (inherits `reading`, adds `space.paragraph` after), `headline` (inherits `reading`, `font.heading.1`), `headerBand` (surface). |
| d) Assignments and targets | `petrol.styles.json` `assignments`, `targets` | `body` → `reading`, `paragraph` → `prose`, `heading.1` → `headline`, `table.header-row` → `headerBand`. CSS 16 px per rem, Typst 0.75 pt per px. `paintFallback: allowed` lets a target without tile support draw the fallback, with a diagnostic. |

Theme resource IDs come from the explicit `resourceNames` table (`color.ink` → `color/ink`). No code derives them by replacing dots. Missing properties inherit, `null` removes, and a zero token is a value.

## Product graph and revisions

| Item | Revision |
|---|---|
| Swift-Styles base | PR #1 at `a2492e2` |
| Swift toolchain (Linux) | 6.4.2-RELEASE, x86_64, Ubuntu 24.04 |
| Swift-Color | 0.2.0 (`e2a41dd`), products `ColorKit`, `Paint`; the tile catalog file is byte-identical to 0.1.1, so the bound `catalogVersion` 0.1.1 and its digests still hold |
| Swift-Typography, Swift-Fonts (fetched, `FontResolution` only) | `0.3.1`, `0.3.1` |
| Font files for rendering | Swift-Fonts `3bc747f`, `Sources/Fonts/Resources/Fonts/SourceSans3/SourceSans3-{Regular,Bold,It}.otf` |
| Typst | 0.15.1 (`9dfd3a08`) |
| Chromium | Playwright 1.66.1 (pinned in CI), its bundled Chromium, Node 22.12.0 |

`DocumentStyleTokens` now depends on `ColorKit` and `Paint`. `DocumentStyles` still imports only Foundation. The Petrol client builds with default traits, so it compiles no Typography or font provider. In CI, a fresh default-trait resolution fetched only Swift-Color. Typography and Fonts are fetched only with `FontResolution`. A local `Package.resolved` left over from a trait build still lists them. [`Scripts/check-graph.py`](../../Scripts/check-graph.py) compares a fresh `Package.resolved` with these pins and lists what was fetched.

## Commands

```sh
swift test                                                     # 139 tests (100 before)
swift test --traits FontResolution --scratch-path .build-fr    # 147 tests (108 before)
swift test --package-path Clients/1-DocumentStyles             # 2
swift test --package-path Clients/2-TokenReader                # 3
swift test --package-path Clients/3-FontResolution             # 5
PROBE_ROOT_ENABLES_FONTRESOLUTION=1 swift test --package-path Clients/4-Mixed   # 2
swift test --package-path Clients/5-Petrol                     # 3
Scripts/render-petrol.sh <out> <Swift-Fonts checkout at 3bc747f>   # needs typst, pdffonts, node + playwright
```

Run the trait build in its own scratch path. After a `FontResolution` build, `.build` keeps `Typography.swiftmodule`. Then `#if canImport(Typography)` in `FontBindingTests` turns true in the default build, and compilation fails on the missing C modules.

## What the run shows

[`samples/summary.json`](samples/summary.json) lists the client's 35 checks, and [`samples/compare.txt`](samples/compare.txt) lists 170 render comparisons. All pass.

| Step | Change | Effect |
|---|---|---|
| `0-original` | none | Body 1 rem = 16 px = 12 pt, heading 1 1.5 rem = 24 px = 18 pt, paragraph space 0.5 rem = 8 px = 6 pt |
| `1-edited` | `font.heading.1` 24 → 28 px, dark `color.ink` → `#CFE7E9`, `space.paragraph` 8 → 12 px | Heading 1.75 rem = 28 px = 21 pt; paragraph space 0.75 rem = 12 px = 9 pt; dark text is `#CFE7E9`, the tile's primary channel keeps `color.pattern`; the paint keys are unchanged |
| `2-tile` | `surface.header` → `TIL-0007` `stripes.diagonal` | The resolved roles and the text key stay the same, and both paint keys change |
| `3-surface` | Placement from a Rhoe offset: cell 12 px, phase X 0.25, 23° | Stored as Paint origin (−2.7615, −1.1722) with phase zero. CSS draws the rotated lattice; Typst draws the allowed fallback `color.paper`. Only the paint keys change |

After both saves the client reopens project A from disk with no network and gets the same output. It also checks these cases:

- A stale draft that tries to save over revision 2 is refused with `revisionConflict`.
- Taking back all four edits restores the original sources and the original style identity.
- Document B was never edited and still compiles to the original output.
- The three example files are byte-identical after the run.

### Three stages per font use

- **Requested:** the protocol's `fonts[].requested`, which is the selector, family name and size in pt.
- **Resolved:** `fonts[].bound`, which is the provider revision, face, index, file and SHA-256. The client hashes the provider file before using it. `verified.state` is `exact` only when the bytes match. With wrong bytes or no provider checkout, a strict export is refused before anything is written (`Clients/5-Petrol` tests).
- **Loaded:** Chromium reports the `Source Sans 3` faces as `loaded`, and its computed sizes, spacing, colors and header background match the protocol. Per element, the DevTools protocol (`CSS.getPlatformFontsForNode`) names the face Chromium drew with: `SourceSans3-Regular` for the paragraph and heading 1, `SourceSans3-Bold` for the `strong` span and the real `th` header cells, and `SourceSans3-It` for the `em` span, so neither bold nor italic is synthesized ([`loaded-chromium.json`](samples/loaded-chromium.json)). The paragraph's own text is checked without the glyphs of its emphasis span. Typst embedded exactly `SourceSans3-Regular`, `SourceSans3-Bold` and `SourceSans3-It` in all eight PDFs ([`loaded-typst.txt`](samples/loaded-typst.txt)).

A family name alone is not evidence. A face with the right name and other bytes leaves the request unverifiable (`familyNameAloneProvesNoFace`). Without the Bold binding, the project reports `face-weight-missing` for `strong`, `table.header-cell` and headings 2–6, and strict export refuses exactly those uses (`missingBoldIsDiagnosedAndRefusedForStrictExport`).

### Output samples

| | Typst (PNG from the PDF) | Chromium |
|---|---|---|
| 0 light | ![](samples/0-original/sample-light.png) | ![](samples/0-original/light-chromium.png) |
| 1 dark | ![](samples/1-edited/sample-dark.png) | ![](samples/1-edited/dark-chromium.png) |
| 2 light | ![](samples/2-tile/sample-light.png) | ![](samples/2-tile/light-chromium.png) |
| 3 light | ![](samples/3-surface/sample-light.png) | ![](samples/3-surface/light-chromium.png) |

### Strict export of paints and family names

`exportFindings(target:)` lists what stops a strict CSS or Typst export before anything is written. Fonts are checked separately through `ResourceEvidence`. The client marks a step `strict: allowed` only when both are clear, and every Petrol step is.

- **Paint identity.** Two digests are kept. `catalogDigest` (`tile-catalog-geometry/1`) is the geometry and feeds the paint key. `catalogSHA256` must match the catalog file the program ships, which is found next to the program without any download. A changed, missing or unrecorded file digest, or changed geometry, gives `paint-identity-unverified`. Reformatting the file changes provenance but not the paint key.
- **Fallback.** A target that cannot draw a tile on a role may draw the binding's `fallback` color only when the profile sets `paintFallback: allowed`. It then reports `tile-fallback-used`. Otherwise it refuses with `tile-required-unsupported` (the binding sets `required`), `tile-fallback-missing` or `tile-fallback-not-allowed`. A refused file starts with a `PREVIEW, not a strict export` line.
- **Typst family names.** Typst selects faces by nameID 1. That equals the family name for Regular, Bold and their italics. Other weights such as Light or Semibold give `typst-family-name-unverified` until the font provider supplies the verified name per face. Swift-Styles parses no font files.

The protocol records `catalogSHA256`, `catalogFile` (`exact`, `changed`, `unverifiable`, `unbound`), the fallback and whether each target draws the tile, the fallback or refuses. It also has `exportFindings` per target.

### Font Studio

`FontStudio` reads the provider's `catalog-projection.json` from a local checkout; nothing is fetched and no font file is parsed.

- **Discover** lists every family with its state at that revision. At Swift-Fonts 3bc747f (`R1-VENDOR-R0`) the Petrol run finds 149 families: 5 `runtime`, 137 `sourceOnly`, 7 `catalogOnly`. The 149 is what this revision states, not a fixed number.
- **Use** offers only catalog faces whose files hash to the catalog digest: 11 faces at 3bc747f, none refused, including the three Petrol faces. A missing or changed file is listed with the reason. A `sourceOnly` or `catalogOnly` family has no face to use.
- **Personal and downloaded faces** (`FontStudio.admit`) need the person's explicit choice, a license, a provenance and bytes that match the recorded digest. The host reads names and metrics from the file; Swift-Styles infers nothing from a name.
- **One selection.** `FontSelection` joins the document's faces and the session's. Equal bytes with the same face index are one resource and keep every provenance. Equal family, weight and style with different bytes are a conflict: a lookup by name returns `ambiguous` and never picks one. `missing(in:)` lists the bound faces the selection lacks. A session face enters the document only through `setFontBinding`, which can be undone.

### Style Studio

`StyleLibrary` keeps style projects in folders and a `library.json` that maps each document to its project. `StyleStudioSession` is one window's draft of one document's project, with its own undo. Windows, document access, permissions and the undo manager belong to the host.

- **Uses.** A session lists the documents that use the project. “For all uses” (`.allUsages`) saves the shared project after the revision check, so every document changes. “Only here” (`.onlyHere`) gives the document its own copy with the edits and records where it came from; the shared project and the other documents stay as they were. With no other use it saves in place.
- **Preview and validation.** `preview()` compiles the draft and returns CSS for both modes, `style.typ` and the diagnostics. An error blocks apply, and an invalid or unchanged draft writes nothing.
- **Two windows.** The second window to apply over the same revision gets `revisionConflict` and keeps its draft; it can reopen or go “Only here”.
- **Templates and files.** A built-in template is never edited: `copy(_:as:)` makes a personal project that records the template name and digest. `exportData` writes one project file; `importProject` reads an untrusted file of at most 1 MiB into a new project and never replaces one. A file that does not compile is refused.

### Assigning styles

`RoleStudio` reads which style each document role uses and where every property comes from: set by a style in the chain, removed by one, or left to the profile's default. The Styles section of `StyleStudioView` shows it per role. All edits write `petrol.styles.json` through the draft, are one undo step each and keep members the studio does not know.

- **Assign.** `assignStyle(_:to:)` gives a role a style or takes it away. Paper has no style; `setPaperColor` sets its token.
- **One role or every use.** `setRoleProperty` changes one role. If the role shares its style, it first gets its own style that inherits from the shared one. `setStyleProperty` changes the style for every role that uses it, also through inheritance; `roles(using:)` lists them. This choice is separate from “Only here” and “For all uses”, which decide the documents.
- **Inherit, remove, set.** `.inherit` drops the style's own entry, `.remove` writes `null` so that the profile's default applies, and `.value` names a token or resource binding. A value needs the right type: a `color` token for the text color, a `dimension` token for space.
- **Styles.** `createStyle`, `createStyle(for:)`, `setStyleParent` and `removeStyle` manage the reusable styles. A cycle and the removal of a style in use are refused.
- **Resource names.** A token used for the first time gets an entry in `resourceNames`, for example `color.pattern` → `pattern`. The name is unique and stays when the token's value changes; existing names stay. Only `paper`, the theme's name for the page color, moves with `setPaperColor`. The compile fills `color/ink` from the body's text color when no used token has the name `ink`.

The compile stays the validator. A text style whose family differs from the bound face, a translucent text color or a size that differs between light and dark is reported and blocks apply. The studio edits the six properties of `StyleDefinition`; weight, slant, alignment and the other role properties still come from the text style token or the profile. It assigns existing tokens and does not create new ones.

### Surface Studio

`SurfaceStudio` is the model a Surface Studio view shows. It lists the bundled catalog by family (14 families, 58 patterns) and, for one paint binding, each channel as `bound`, `missing` or `unused`, plus the placement. Edits go through the draft and can be undone: `setTile`, `setTileChannel` and `setTilePlacement`.

- **Pattern switch.** A switch keeps all channel bindings. A channel the new pattern needs and nothing binds is `missing`, and the compile names it (`tile-channel-missing`). A bound channel the pattern does not use stays as `unused` for a switch back. The tests remove each required channel of every pattern in turn, 169 cases, and each names exactly that channel.
- **Placement.** `anchorX`, `anchorY` (CSS px, relative to the filled box), `phaseX`, `phaseY` (cell fractions) and `rotation` (clockwise degrees) are stored in Paint's convention: the phase moves along the page axes, then the cell rotates. Zero values are removed from the file, so a reset leaves it as before. The protocol records the placement per paint.
- **Import from Rhoe or GraphicsDesign.** These read the tile at `B⁻¹(x − A) + φ` with `B = R(θ)·diag(w, h)`, so their phase moves along the rotated cell axes. `TilePlacement.fromRhoe` folds it into the origin, `T = A − B·(frac φx, frac φy)`, with phase zero. A test samples both conventions at several points and angles; they agree up to whole cells. Non-finite values and empty cells are refused. Existing Paint data is read as it is.
- **Cells, phase, transparency, shear.** `cellHeight` makes a rectangular cell (`setTileCell`); CSS, Typst and the paint key use both edges. A negative Paint phase is the same lattice one cell over; the donor conversion floors it, so −0.25 and 0.75 give the same origin. Tile channels must be opaque (`tile-channel-alpha`). A donor basis given as two cell edges converts when it is a rotated rectangle; a sheared basis is refused with its shear angle and a mirrored one as `mirrored`, because Paint draws no affine cells.
- **Seams in every output.** The render draws a 36 pt / 48 px swatch of each tile as Typst raster, as Typst PDF rasterized by `pdftoppm`, as Typst SVG drawn by Chromium and as the CSS background in Chromium. Each must repeat exactly one cell over, show no larger step across a cell edge than inside a cell, and contain every channel color (the antialiased dot of `dots.fine` within 32/255). All 26 swatches pass; the rotated CSS tile is checked for its channels only.
- **Targets.** CSS draws an axis-aligned tile as a repeating cell and a rotated one as a single SVG over the box, so the lattice stays continuous. Typst tilings are axis-aligned: a rotated tile there draws the allowed fallback (`tile-fallback-used`) or refuses strict export when the binding is `required`.

### Native output on Apple

On Apple platforms the client also lays out the heading and both paragraphs with Core Text (`nativeText(mode:blocks:fontFiles:)`). Fonts come from the verified files by face index, never by family name, and 16 CSS px are 16 layout points. Each step writes `native-<mode>.png` and `native-<mode>.json`, which lists every run's PostScript name, source file, size and color plus the line baselines. In the macOS CI job, [`Scripts/check-native.py`](../../Scripts/check-native.py) compares them with the protocol: every role of the sample must have runs (a page without the `strong` or `emphasis` run fails), Regular for heading and paragraph, Bold for `strong`, Italic for `emphasis`, sizes in points equal to CSS px, ink, paper, line pitch and paragraph space. The artifact is `petrol-macos`. The native target does not draw the table or tile surfaces yet, and the report says so.

### Back to a plain theme

`legacyThemeExport()` writes the generated theme in DocumentStyles' own format 4. The theme resolves to the same roles and `styleIdentity`, and a `ThemeLibrary` imports it as a personal copy. What the theme cannot hold is listed line by line in [`legacy-lost.txt`](samples/0-original/legacy-lost.txt): bound faces with revision, index and digest, the tile with its channels and fallback, the DTCG source with aliases and modes, reusable styles and the target settings. Export never changes the project files, so the full version stays.

## Diagnostics found by rendering

These come from the real output, not from synthetic cases. Each step has a `diagnostics.txt`.

1. **Typst paragraph gap (fixed in the shared projector).** `TypstThemeProjector` wrote the CSS margin alone as `par.spacing`. In Typst that value replaces the leading, so paragraphs had no visible gap. The projector now writes `spacing: <leading> + <margin>` (`0.8em + 6pt`), which changes `theme.typ` for every consumer of this package. The render measures the gap in the PDF: the space between the paragraphs exceeds the line pitch by exactly the margin (6 pt, 9 pt after the edit). `style.typ` still sets the table's `above` to the same gap, because the table rule otherwise crosses the descenders.
2. **Weights without a face (fixed).** With only Regular bound, the 700 roles were synthesized in Chromium and set in Regular by Typst. Bold and Italic are now bound; the missing-Bold case stays as a test with `face-weight-missing` and a strict-export refusal.
3. **Text over a tile (fixed).** The tile's primary channel used `color.ink`, so header text reached 1:1 on the dots. The pattern now uses `color.pattern`. The lowest header-text ratio over any channel is 7.84:1 light and 6.33:1 dark, 5.20:1 dark after the ink edit, and the same after the tile swap; the render checks these colors in the CSS and in `style.typ`. Binding `primary` to `color.ink` stays as a negative fixture that must report `tile-low-contrast` in both modes (`inkOnThePatternIsANegativeFixture`).
4. **Code font.** DocumentStyles defaults code to Menlo, which is not verified here, so Typst falls back (`fontFallback`, `font-family-unavailable`).
5. **Table rules (fixed in the profile).** Typst drew a 0.5 pt grid, while the CSS projector only colored borders whose geometry it leaves to the host, so the page showed none. Both targets now draw one 0.5 pt rule below each row in the table rule color, with no vertical rules (`table-rules-profile`). The render counts the strokes in Typst's SVG (3 horizontal, 0 vertical, color from the protocol) and reads every cell's borders in Chromium. Chromium draws 0.5 pt (0.667 CSS px) as one device pixel at scale 1.
7. **Cell box and heading gap.** Chromium centers `th` and sets cells without inset. Typst aligns header cells left with its default inset. Typst also sets heading 1 with `below: 0pt`, so the first paragraph sits closer to the heading than in Chromium. There are no diagnostics for these yet.
6. **Tile limits.** CSS draws a rotated tile as one SVG over the box. Typst tilings are axis-aligned, so a rotated tile there takes the fallback path with the reason in the diagnostic; `tile-rotation-unsupported` is gone. Tiles are drawn only on `table.header-row` in Typst and on table, code and quote selectors in CSS. Other roles get the explicit fallback color where the profile allows it (`tile-fallback-used`); otherwise a preview shows the background color and strict export refuses. Typst uses `relative: "parent"` for one origin across the row. Chromium positions the row background per row.

## Not checked

- **Native output on Apple.** Core Text output of text roles is checked on macOS only. Tables, tiles, a SwiftUI or TextKit view, iOS and visionOS destinations and an Xcode project are not checked yet.
- **DTCG schema.** The official schema could not be fetched from this environment. The `dtcg-schema` CI job validates the Petrol resolver document against `designtokens.org/schemas/2025.10/resolver.json`. Source-only token files and the legacy profile are not schema-checked yet.
- **Not covered yet:**
  - The TypstDocs mapping (`TypstDesignTokens.swift`) was not available as a reference.
  - Mesh, gradients and 20/44-role migration were not exercised.
  - The Petrol-v3 personal case was not exercised.
  - Studio views, a Google Fonts source in Font Studio, Font Studio catalog states, glyph paths, illustrations, stickers and archives are open work. Style, Font and Surface Studio have their models only.
- **Save is not fully atomic.** It writes a complete new folder, moves the old one aside and moves the new one in. A crash between the two moves leaves the previous version under a `.previous-…` name next to the project.
- **Key order is not preserved.** JSON edits keep unknown fields and metadata, but saving sorts keys.

## Rollback

All additions are new files plus four small source changes. Surface Studio adds optional `anchorX`/`anchorY` to `PaintBinding`, so older readers ignore them:

- `DTCGResolver` accepts `$description`, `$extensions`, `$deprecated` and the optional color `hex`, and adds `profile()` and `resolveStrict`.
- `SHA256Digest` is `package`-visible.
- `DocumentStyleTokens` depends on Paint and ColorKit.
- `Package.swift` declares that dependency.

Existing APIs, stored themes, `styleIdentity` and the 120 golden lines are unchanged. One shared output changed on purpose: `TypstThemeProjector` now writes `par.spacing` as leading plus margin. Reverting the commit restores the bootstrap state. No consumer, tag or pin was changed.
