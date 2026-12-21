# Release preparation

State of the bootstrap on `codex/styles-bootstrap` and what a first tagged release still needs. Nothing
here tags, publishes or changes another repository.

## Products and boundaries

| Product | Depends on | Boundary |
| --- | --- | --- |
| `DocumentStyles` | Foundation | Themes, roles, overrides, CSS and Typst projections. No tokens, fonts or UI. |
| `DesignTokensCore` | Swift-Color (`ColorKit`, `Paint`) | One strict DTCG 2025.10 resolver. Bundled inputs: X07B (legacy), CT-D01, the Graphics-Design foundation scale. No concrete colour catalogue. |
| `DocumentStyleTokens` | the two above, Swift-Color | The only place that maps token paths to document roles; style projects, studios' portable models, Surface and Glyph surfaces, Petrol pipeline. |
| `DesignTokens` | `DesignTokensCore`; Swift-Typography with trait `FontResolution` | Compatibility facade (`Theme`, `TokenValue.font`, `FontBindings`). Without the trait it compiles no Typography. |
| `DocumentMedia` | `DocumentStyles` (digest only) | Optional media providers, contract v1 ([DocumentMedia.md](DocumentMedia.md)). A pure model client links no media. |
| `FontLibrary` | Foundation | Personal font library and optional Google Fonts operations. |
| `DocumentStylesUI`, `FontLibraryUI` | Apple only | Studio windows on the portable models. |

The default build fetches only Swift-Color. `FontResolution` adds Swift-Typography `4f51934` and, through
it, Swift-Fonts `b6f6d64`, swift-crypto and swift-asn1. `Scripts/check-graph.py` checks both graphs in CI.

## Checks

- Linux (Swift 6.4.2): package tests in both trait configurations, clients 1–5, 7 and 8, the foundation
  source comparison, and the Petrol render in Chromium and Typst with `Scripts/compare-petrol.py`.
- macOS 26 (Xcode Swift 6.3.3): all products including the UI, the Petrol client, client 8, native Core
  Text output with `Scripts/check-native.py`, and client 6 (two studio windows, keys, accessibility).
- DTCG 2025.10 schema validation of the Petrol resolver.

## Clients

| Client | Shows |
| --- | --- |
| 1-DocumentStyles | Styles alone, no tokens or fonts. |
| 2-TokenReader | Portable tokens without a font provider. |
| 3-FontResolution | The compatibility facade with exact faces. |
| 4-Mixed | A graph that enables the trait from the root. |
| 5-Petrol | DTCG source to CSS, Typst and native output, offline. |
| 6-StudioUI | Apple studio windows (macOS CI). |
| 7-Glyphs | Real shaping filled with a Paint surface. |
| 8-FontPacks | Opt-in font pack with Fonts and Typography pinned together. |

## Migration notes for consumers

- `Swift-DocStudio` users: the products `DocumentStyles`, `DocumentStylesUI`, `FontLibrary` and
  `FontLibraryUI` keep their names. Switch the package in one step: a graph with both packages has two
  modules of the same name and does not resolve.
- `Swift-DesignTokens` users: the `DesignTokens` module and API are unchanged with trait `FontResolution`.
  Without it use `DesignTokensCore` and `PortableTheme`.
- Typst paragraph spacing now equals the CSS output (`leading + after`); DocStudio wrote `after` only.
  The same theme gives larger paragraph gaps in Typst.
- Fonts in optional packs (for example IBM Plex Sans in the Sans pack, UnifrakturMaguntia in the
  Blackletter pack) report `packNotLinked` until the host links the pack. They are never replaced by
  another face.
- `MediaAvailability` has new cases; a tampered file reports `digestMismatch` instead of `fileUnverified`.
- The Graphics-Design foundation scale is available as `DTCGResolver.foundation()`, paths unchanged.
  Its semantic colours need a colour source: `foundation(colors:)`.

## Blockers and changes in adjacent repositories

1. **Swift-Color:** a DTCG colour resource for `color.named` and `color.ramp` (and the palettes, gradients
   and paint presets now in Graphics-Design). Until then the foundation's semantic colours resolve only
   against a host-supplied source. Graphics-Design keeps a duplicate of the 58-pattern catalogue that is
   byte-identical to Swift-Color's.
2. **Foundation dark mode:** the foundation has light semantic colours only; a `mode` modifier with dark
   values is needed before it can drive documents alone.
3. **Swift-DesignTokens PR #6** pins Swift-Typography `65d86b5`; it must move to `4f51934` together with
   any consumer that also depends on Swift-Styles.
4. **Swift-Typography and Swift-Fonts** have no semantic versions that SwiftPM can resolve from a tag;
   a tagged Swift-Styles needs them, since a tagged package cannot depend on a bare revision.
5. **StyleTheme scale kinds:** radius, stroke and marker are not theme scale kinds, and spacing must be
   above zero. 22 foundation dimensions stay DTCG-only until a format change is agreed.
6. **Built-in themes** share `scale/body` between body text and code, so a 14 px code composite cannot be
   applied without a separate code step.
7. **DTCG reader:** `rem` dimensions, `fontFamily` stacks and group `$type` inheritance are not read yet;
   the reader presets need `rem` for a DTCG form.
8. **Native output** draws text runs only; tables and tile surfaces are reported as not drawn. Variable
   faces are verified and resolved (client 8) but not rendered natively.
9. **Media providers:** Swift-Stickers and Swift-Illustrations have no package on their default branch yet.
