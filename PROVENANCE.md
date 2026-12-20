# Source provenance

Both upstream repositories distribute Swift sources under Apache 2.0. Their identical [license](LICENSE) is included. This is a local integration snapshot from open development branches. Keep these records with the sources.

- [Swift-DesignTokens, e12ff76](https://github.com/ThorFuchs/Swift-DesignTokens/tree/e12ff7675dc9d62d39b7f45504ae67fa2d334f99/Probes/SwiftStyles) supplies `Styles`, `Golden` and the four `Clients`. It includes the CT-D01 candidate from [9ab3771](https://github.com/ThorFuchs/Swift-DesignTokens/tree/9ab3771b0da8049bd87f7ce19199e77cd3623020). The sorted-key reference was generated against [c8b2f10](https://github.com/ThorFuchs/Swift-DesignTokens/tree/c8b2f105cb5439fea97fb23048e5b6461308c345).
- [Swift-DocStudio, ab6ab97](https://github.com/ThorFuchs/Swift-DocStudio/tree/ab6ab97a53fd09a0c5a27db212244abe829d5290) supplies `Sources/DocumentStyles`, `Sources/FontLibrary`, both corresponding test directories and the `DocumentStylesUI` and `FontLibraryUI` sources. This includes the experimental `ResourceEvidence` SPI.
- `Sources/FontLibrary/Resources/UnicodeBlocks-18.0.0.txt` retains its original header. See the [Unicode license](UNICODE-LICENSE.txt) and [upstream terms](https://www.unicode.org/terms_of_use.html).

Integration changes include a combined manifest, repository-relative client paths, self-contained files in place of upstream symlinks, destination-unit conversion in `DocumentStyleTokens.swift`, and new `StylePipelineTests.swift` and `PaintTests.swift`. The package excludes upstream workflows, build outputs, generated logs, fonts and unrelated products. Resolve external dependencies from their respective upstream repositories.
