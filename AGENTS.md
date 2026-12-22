# Working on Swift-Styles

Read README.md and PROVENANCE.md before changes. Check the current branch, active pull requests, manifests, tests and resolved dependency graph. This initial snapshot combines development branches. Reconcile later upstream changes by component.

- Keep one portable DTCG resolver in DesignTokensCore. Only DocumentStyleTokens connects token paths to document roles. DocumentStyles must keep working without Typography, DesignTokens or SwiftUI.
- Enable FontResolution explicitly for the legacy facade. Preserve JSON and import compatibility in the enabled graph. Run the four external clients in README.md. Record fetched repositories separately from compiled products.
- Use Swift-Color for paint and geometry. Keep font resources and shaping in their providers. Preserve explicit resource IDs, units, origin and revision. Opening a document must work offline.
- Test data loss before editing stored themes. Keep originals on failure. Keep the resource evidence experiment gated until a real backend proves the binding.
- Keep public tests independently runnable. Exclude private documents, private links, credentials, personal media and external build-time downloads of source files. Keep Apple integrations conditional.
- Include test commands, platform coverage and remaining limits with the change. Coordinate breaking consumer switches separately. No downstream pin updates or release actions as part of this bootstrap.
