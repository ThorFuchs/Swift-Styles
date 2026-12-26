# Swift-Styles

Development snapshot for a modular Swift style package. The first path goes from a local DTCG resolver through a document role to a resolved type scale and a font request. The model stays independent of SwiftUI and installed fonts.

| Import | Use |
|---|---|
| `DesignTokensCore` | Portable DTCG subset, contexts, aliases and values. Use `resolvePortable`. `DTCGResolver.foundation(colors:)` reads the Graphics-Design foundation scale. |
| `DocumentStyles` | Theme roles, overrides, validation, CSS, Typst and [LaTeX](Docs/LaTeXElements.md) projections and [styles for Word and OpenDocument](Docs/OfficeElements.md). `PageStyle` sets paper, margins, columns, headers and footers beside the theme, for Typst, LaTeX, CSS, DOCX and ODT, and is edited in Page Studio (`PageStudioView` in `DocumentStylesUI`): [Docs/PageStyle.md](Docs/PageStyle.md). Resource evidence is experimental SPI. |
| `DocumentStyleTokens` | Map typography token paths to role resources. Compile a style project (DTCG source, resource bindings, styles, role assignments) into a theme plus bound font faces and tiles, project it to CSS and Typst, and edit, save and reopen it. |
| `DesignTokens` | Enable `FontResolution` explicitly to use the compatibility facade, `Theme`, `TokenValue`, `resolve(context:)` and CT-D01 bindings. |
| `DocumentMedia` | Motifs from optional offline providers (Swift-Illustrations, Swift-Stickers): a stored `MediaReference` (provider ID, ID, revision, variant), a `MediaRegistry` that reports availability, and `OfflineMediaProvider` for a folder with `media-provider.json`, license, provenance and digests. A missing provider keeps the reference; styles never name, replace or recolor a motif. Contract: [Docs/DocumentMedia.md](Docs/DocumentMedia.md) (collections, revisions, digests, admission status, search and preview; every miss has its own state). |
| `ResourceDelivery` | Load single packs, such as one font family, from fixed addresses into a checked local store, only when a person asks. No server is named or needed to open a document. See [Docs/ResourceDelivery.md](Docs/ResourceDelivery.md). |
| `FontLibrary` | Personal library, storage, imports, favorites, collections and optional Google Fonts operations. |
| `DocumentStylesUI` | Apple studio windows on the style project model: `StyleStudioView` (uses, styles per document role, colors, [palettes and gradients](Docs/ColorTools.md), scale, surfaces, fonts, light and dark preview, apply only here or for all uses) and `FontStudioView` (discover the catalog, load a family the app doesn't contain when the person asks, use checked faces, import a personal file with license and origin). `FontSessionModel` gives every window the same session faces. `HarmonyPicker`, `GradientEditor` and `MeshEditor` work in any window. `StyleExportView` exports a style, for example as a Word template. The older `ThemeEditorView` stays. |
| `FontLibraryUI` | SwiftUI surfaces for the personal font library: a simple list and the [library window](Docs/FontLibrary.md). |

```swift
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens

let values = try DTCGResolver.typographyCandidate().resolvePortable()
let mapping = DocumentStyleTokenMap(typography: [.body: "font.body"])
let theme = try mapping.resolve(values, in: BuiltinThemes.readerPresets[0])
print(theme.light.style(for: .body).size?.points as Any) // 12 pt
```

`StyleDocument` keeps a complete style in [one file](Docs/StyleDocument.md) that every app can open, and `StyleExporter` turns it into [templates for Word and OpenDocument](Docs/StyleExport.md), CSS, Typst, LaTeX or design tokens.

Diagram hosts choose `DiagramProfile.v1` by name: one theme, eight typography roles and, with `FontResolution`, a font binding for each of them. `DiagramProfile.rounded` is a second look with rounded marks, a light gradient and Inter, and `StyleBindings.shape(in:)` reads its corners, gaps and node boxes. See [the diagram profile](Docs/DiagramProfile.md).

Chart hosts add `ChartScaleProfile.v1`, or `.rounded` with the rounded profile, for category order, sequential and diverging scales, missing values and lines. See [the chart scales](Docs/ChartScales.md).

`ResolvedTheme.losses(in:)` names every value that a theme sets and CSS, Typst or LaTeX drops. See [what each target supports](Docs/TargetSupport.md). Quotes, code, figures and alerts can have [padding, borders and rounded corners](Docs/BoxStyle.md). `CSSThemeProjector.epubStylesheet(for:)` writes the [style sheet of an e-book](Docs/EPUBStyle.md). Nodes, edges, notes and the other [parts of a diagram](Docs/DiagramParts.md) have roles of their own, and so do keywords, comments and the other [words of a code block](Docs/CodeRoles.md) and the [title block and table of contents](Docs/TitleAndContents.md).

## Local checks

Keep the directory name `Swift-Styles` when using the path-based client manifests. The manifest uses Swift tools 6.1 for traits. The development check uses Swift 6.4.2 on Linux. For the optional font build on Linux install pkg-config, HarfBuzz and FreeType development headers. Dependency resolution needs access to the public repositories on a cold machine.

```sh
swift --version
swift package dump-package
swift test
python3 Scripts/check-graph.py . default
swift test --traits FontResolution --scratch-path .build-fontresolution
python3 Scripts/check-graph.py . fontresolution .build-fontresolution
swift test --package-path Clients/1-DocumentStyles --disable-dependency-cache
swift test --package-path Clients/2-TokenReader --disable-dependency-cache
swift test --package-path Clients/3-FontResolution --disable-dependency-cache
PROBE_ROOT_ENABLES_FONTRESOLUTION=1 swift test --package-path Clients/4-Mixed --disable-dependency-cache
swift test --package-path Clients/5-Petrol --disable-dependency-cache
swift run --package-path Clients/7-Glyphs glyph-line Examples/Petrol <out-dir>
swift run --package-path Clients/8-FontPacks font-packs <out-dir>
Scripts/check-resource-delivery.sh <new work-dir>
Scripts/check-diagram-profile.sh <out-dir> [<Swift-Styles commit on GitHub>]
Scripts/check-chart-scales.sh <out-dir> [<Swift-Styles commit on GitHub>]
swift run --package-path Clients/6-StudioUI studio-ui-check Examples/Petrol <out-dir> --font-root <Swift-Fonts checkout> # macOS only
Scripts/render-petrol.sh <out-dir> <Swift-Fonts checkout at 3bc747f>
Scripts/check-page-style.sh <out-dir>
Scripts/check-latex-theme.sh <out-dir>
Scripts/check-office-theme.sh <out-dir>
Scripts/compare-designtokens.sh <Swift-DesignTokens checkout at 0.3.0> <work-dir>
Scripts/check-media-clients.sh <Swift-Illustrations checkout> <Swift-Stickers checkout> <work-dir>
```

Build the `FontResolution` trait in its own `--scratch-path`. A shared `.build` makes `canImport(Typography)` true in a later default build. [Docs/Petrol](Docs/Petrol/README.md) records the first path from a DTCG source to rendered CSS and Typst output.

Use fresh build directories to inspect checkouts. The compatibility build requires Swift-Typography from 0.3.1 up to the next minor, which brings Swift-Fonts 0.3.x (resolved: Typography 0.3.2 and Fonts 0.3.2, pack-aware runtime packs; `sans.rounded` is Comfortaa). Clients 3, 4, 7, 8, 10 and 13 resolve this graph from tags; client 4's root also requires Typography 0.3.x directly, as a diagram host does, and still gets one Typography and one Fonts. `Scripts/check-graph.py` prints the resolved versions and revisions, the fetched repositories and the compiled modules per package as separate lists. Plex and UnifrakturMaguntia now live in optional packs, so without a linked pack they report `packNotLinked`, never another face. Swift-Color 0.2.0 supplies the paint catalog and the foundation colour catalogue (`DTCGResolver.foundationWithColorCatalog()`). Keep the explicit root trait for the mixed path graph while investigating transitive resolution.

## What the tests establish

- The six built-in themes and legacy token encodings have reference cases. The compatibility suite checks 120 lines of sorted-key JSON.
- The adapter converts CSS pixel sizes to the destination scale's unit. The reference profile uses 16 CSS pixels per rem. 18 px becomes 1.125 rem and 13.5 typographic points.
- The portable test exercises all 58 tiles from Paint with two token palettes and checks all 169 missing-channel cases for each palette. This verifies SVG generation and binding validation. Visual parity, raster and PDF output remain separate checks.
- Synthetic font identities exercise evidence and strict failure paths. The Petrol run hashes the bound Source Sans 3 Regular, Bold and Italic files and compares them with what Chromium loaded and what Typst embedded. On macOS, Core Text lays out the same sample from the verified files, and every role of the sample (heading, paragraph, strong, emphasis) must have a run with its bound face.

- Every one of the 58 catalog fills, bound through the Surface Studio channels, compiles with text contrast of at least 4.5:1 and reaches CSS, Typst and SVG in light and dark (`everyCatalogFillReachesEveryTargetInBothModes`).
- The Graphics-Design foundation scale (75 tokens, paths unchanged) resolves strictly as DTCG 2025.10; its ten semantic colours resolve only against a supplied colour source and map to the `StyleTheme` colours of every built-in theme.
- The six built-in themes and four reader presets export as DTCG 2025.10 resolver documents, resolve strictly in both modes (rem on a 16 px base) and read back byte-identical (`StyleThemeDTCG`).
- Color, Scale, Surface and Font edits share one draft with undo and redo; a refused edit records nothing.

- On macOS, client 6 opens two Style Studio windows on two documents that share the Petrol style. It checks that the drafts stay apart, that Command-Z, Shift-Command-Z, Command-S and Option-Command-S undo, redo and apply, that the second window cannot overwrite the first, that Escape asks before discarding, that Tab moves the focus and that every control in every section has an accessible name. It writes a screenshot per section.

- Client 7 shapes “B O office” in Source Sans 3 Regular through Swift-Typography (0.3.x, HarfBuzz and FreeType) and fills the line with the Petrol header surface through `GlyphSurface`. It checks nine glyphs for ten characters with UTF-8 clusters 0–5 and 7–9 (the ff ligature), three contours for B, two for O, a space with an advance and no contour, one fill for the line, the stroke after the fill and the text kept in the SVG. The client and the package share the Typography pin. Color emoji and band geometry are not covered.

- Font Studio reads the projection's `runtime.pack` and verifies each face in the base bundle or in the pack the host links (`FontFileRoots`). A face of an unlinked pack is `packNotLinked`, distinct from a missing file or other bytes; discovery never depends on what is linked. Bindings keep `pack`. Client 8 links the Sans pack from Swift-Fonts 0.3.1 and checks IBM Plex Sans Italic and `sans.rounded` (Comfortaa) against Swift-Typography 0.3.1's resolver. Its provider revision comes from its own `Package.resolved` (`FontStudio(projection:packageResolved:)`), and `checkEvidence(resolvedRevision:)` refuses a stale revision even when every face verifies.

- A stored binding reopens by its bytes and face index (`FontStudio.reopen`): from the catalogue, from a face the person installed, or from the binding's own file where the host still has it. Otherwise it stays unchanged and says why: `notInCatalog`, `packNotLinked` or `digestMismatch`. A Quicksand binding saved against Swift-Fonts 0.3.0 is never answered with Comfortaa, which `sans.rounded` names from 0.3.1 on.

- Swift-DesignTokens 0.3.0's eleven tests run unchanged against the `DesignTokens` facade in a separate build; all 141 public 0.3.0 symbols are present with the same declarations and the four bundled JSON resources are byte-identical (`Scripts/compare-designtokens.sh`).

## Stability

From 1.0.0 on the package follows [semantic versioning](https://semver.org). `DocumentStyles`, `DocumentMedia`, `ResourceDelivery`, `FontLibrary` and `FontLibraryUI` break only with a new major version.

Four products are excepted, because their API shows types of packages that are below 1.0:

| Product | Types from |
|---|---|
| `DesignTokensCore` | Swift-Color |
| `DesignTokens` | Swift-Color, and Swift-Typography with the trait `FontResolution` |
| `DocumentStyleTokens` | Swift-Color, `DesignTokensCore` |
| `DocumentStylesUI` | `DocumentStyleTokens` |

They can change with a minor version until those packages reach 1.0.

A new case of `DocumentStyleRole` is a minor version: documents get new parts, and each part needs a role. Give every `switch` over it a `default`. Raw values such as `heading.1` never change their meaning, and a style that was saved with an older version still opens.

## Before adoption

Qualify the supported Swift toolchains, the Apple UI products, the package graph and each consumer separately. Complete source-preserving interchange, document-scoped selection and the studio workflow before switching users. Existing packaged resolver examples are compatibility inputs. Validate new interchange against the appropriate DTCG 2025.10 schema. Avoid combining a legacy and a replacement package that offer the same module.

See [release preparation](Docs/Release.md) for products, checks, migration notes and blockers, and [source provenance and licenses](PROVENANCE.md).
