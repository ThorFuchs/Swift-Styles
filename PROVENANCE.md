# Source provenance

Both upstream repositories distribute Swift sources under Apache 2.0. Their identical [license](LICENSE) is included. This is a local integration snapshot from open development branches. Keep these records with the sources.

- [Swift-DesignTokens, e12ff76](https://github.com/ThorFuchs/Swift-DesignTokens/tree/e12ff7675dc9d62d39b7f45504ae67fa2d334f99/Probes/SwiftStyles) supplies `Styles`, `Golden` and the four `Clients`. It includes the CT-D01 candidate from [9ab3771](https://github.com/ThorFuchs/Swift-DesignTokens/tree/9ab3771b0da8049bd87f7ce19199e77cd3623020). The sorted-key reference was generated against [c8b2f10](https://github.com/ThorFuchs/Swift-DesignTokens/tree/c8b2f105cb5439fea97fb23048e5b6461308c345).
- [Swift-DocStudio, ab6ab97](https://github.com/ThorFuchs/Swift-DocStudio/tree/ab6ab97a53fd09a0c5a27db212244abe829d5290) supplies `Sources/DocumentStyles`, `Sources/FontLibrary`, both corresponding test directories and the `DocumentStylesUI` and `FontLibraryUI` sources. This includes the experimental `ResourceEvidence` SPI.
- `Sources/FontLibrary/Resources/UnicodeBlocks-18.0.0.txt` retains its original header. See the [Unicode license](UNICODE-LICENSE.txt) and [upstream terms](https://www.unicode.org/terms_of_use.html).

Integration changes include a combined manifest, repository-relative client paths, self-contained files in place of upstream symlinks, destination-unit conversion in `DocumentStyleTokens.swift`, and new `StylePipelineTests.swift` and `PaintTests.swift`. The package excludes upstream workflows, build outputs, generated logs, fonts and unrelated products. Resolve external dependencies from their respective upstream repositories.

## Petrol document profile

`Examples/Petrol`, `Clients/5-Petrol`, `Scripts`, `Docs/Petrol` and the `Style*.swift` files in `Sources/DocumentStyleTokens` are new work in this repository under Apache 2.0. The example data is written for public tests. It names Source Sans 3 (Adobe, SIL Open Font License 1.1) (Regular, Bold and Italic) by the file digests that [Swift-Fonts at 3bc747f](https://github.com/ThorFuchs/Swift-Fonts/tree/3bc747f0b513def3c78845c85d8a02a4706b5929/Sources/Fonts/Resources/Fonts/SourceSans3) records, and Swift-Color Paint tiles `TIL-0001` and `TIL-0007` by catalog ID. Neither the font files nor tile data is copied here. The rendered samples in `Docs/Petrol/samples` show text set in that font.

## Foundation tokens

`Sources/DesignTokensCore/TokenData/foundation-resolver.json` and `foundation-semantic-colors.json` are taken from [Swift-Graphics-Design at f37d137](https://github.com/ThorFuchs/Swift-Graphics-Design/blob/f37d13760d7980f4716add0dc89656b4e5244676/Sources/GraphicsDesign/Resources/foundation.tokens.json) (Apache 2.0, file SHA-256 `99e74b4a…1970`, last changed in `e1cf595`). They hold its `dimension`, `font` and `typography` groups (75 tokens) and the ten `color.semantic` aliases, with paths and values unchanged. The 329 concrete colours (`color.named`, `color.ramp`) are not copied; they belong with the colour provider. [`Scripts/foundation-import.py`](Scripts/foundation-import.py) writes the files and, in CI, checks them against that revision.

## Diagram profile

`Sources/DesignTokensCore/TokenData/diagram-v1-resolver.json` is derived from the bundled `x07b-resolver.json` (Swift-DesignTokens, see above). It adds `name` and `version` and changes the value of `primitive.font.body`; every other value is unchanged, which `DiagramProfileTests` checks. `diagram-v1-font-bindings.json` and `Clients/10-DiagramProfile` are new work in this repository under Apache 2.0. No font file is copied. `diagram-rounded-v1-resolver.json` starts from `diagram-v1-resolver.json` with other colours, Inter as the family name and new shape tokens; `diagram-rounded-v1-bindings.json` adds six roles to `x07b-bindings.json`. The category colours are values that Apple publishes in the Human Interface Guidelines.
