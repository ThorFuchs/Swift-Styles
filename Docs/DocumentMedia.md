# DocumentMedia integration contract, version 1

`DocumentMedia` is the common interface between documents, the studios and optional offline media
providers such as Swift-Stickers and Swift-Illustrations. Providers stay independent packages; a
document model links neither of them, and a client without media builds and runs unchanged.

## Rules

- A motif is document content. A style or theme never names, swaps, recolors or removes one.
- A document stores a `MediaReference`. It is kept exactly as stored, also when the provider, the motif
  or the file is missing, so opening and saving never loses it.
- Nothing is substituted and nothing is downloaded. Every miss has its own `MediaAvailability`.
- Only `admitted` motifs are offered and shown by default. A host can admit `candidate` (review) or
  `testOnly` (fixtures) explicitly with `MediaRegistry(_:admitting:)`.

## Provider manifest (`media-provider.json`)

Format `swift-styles.media-provider/1`. Fields marked optional may be left out; older manifests read
unchanged.

```json
{
  "format": "swift-styles.media-provider/1",
  "provider": "swift-stickers",
  "revision": "1.2.0",
  "catalogRevision": "R1",
  "items": [{
    "id": "meetings.one-to-one",
    "title": "One to one",
    "license": "CC0-1.0",
    "provenance": "drawn for the pack, source commit abc1234",
    "collection": "business-studio",
    "version": "1",
    "status": "admitted",
    "keywords": ["chair", "meeting"],
    "accessibilityLabel": "Two chairs facing each other",
    "variants": [
      {"name": "original", "file": "meetings/one-to-one.svg", "sha256": "…", "mediaType": "image/svg+xml",
       "role": "original", "width": 512, "height": 512, "bytes": 4120},
      {"name": "preview", "file": "meetings/one-to-one-24.png", "sha256": "…", "mediaType": "image/png",
       "role": "preview", "width": 24, "height": 24, "bytes": 610}
    ]
  }]
}
```

| Need | Field |
| --- | --- |
| Stable semantic ID | `items[].id` (dotted, never reused for another motif) |
| Provider and catalogue revision | `revision`, `catalogRevision` (optional) |
| Motif, collection, variant | `id`, `collection` (optional), `variants[].name` |
| Motif revision | `version` (optional) |
| File digest and provenance | `variants[].sha256`, `provenance` |
| License and availability | `license`, `status` (`admitted`, `candidate`, `testOnly`, `planned`; default `admitted`) |
| Search and preview | `title`, `keywords`, `accessibilityLabel`, a variant with `role: "preview"` |
| Size limits | `variants[].bytes`, `width`, `height` (optional) |

Paths must stay inside the provider folder; duplicate IDs or variant names and items without license or
provenance are refused when the manifest is read.

## Stored reference

`MediaRegistry.select(provider:item:variant:)` pins everything a later check needs:

```json
{"provider": "swift-stickers", "id": "meetings.one-to-one", "revision": "1.2.0", "collection": "business-studio",
 "resourceRevision": "1", "catalogRevision": "R1", "sha256": "…"}
```

`reference(provider:item:variant:)` is unchanged and stores only provider, ID, revision and variant. A
reference without the new fields encodes byte for byte as before.

## Resolution

`MediaRegistry.resolve(_:)` checks in this order and stops at the first miss:

| Availability | Meaning |
| --- | --- |
| `providerMissing` | The provider package is not linked or not supplied. |
| `itemMissing` | The provider has no motif with this ID. |
| `collectionMissing(c)` | The motif is no longer in the stored collection. |
| `revisionUnavailable(stored:installed:)` | The installed motif version differs from the stored one. |
| `notAdmitted(status)` | The motif exists but this host does not admit its status. |
| `variantMissing(name)` | The stored variant is gone. |
| `selectionChanged(expected:found:)` | The manifest now lists another file under the same ID. |
| `invalidContent(reason)` | Too large, wrong size or refused by the host's `validate` closure. |
| `fileMissing(file)` | The manifest names a file that is not there. |
| `digestMismatch(file)` | The file on disk does not match its manifest digest. |
| `fileUnverified(file)` | A custom provider returned no bytes and gave no reason. |
| `available` | `data` holds the verified bytes. |

A differing provider `revision` alone is not a miss; it is reported in `installedRevision`. Supplying the
provider later resolves the same reference without any stale state.

## Studio use

`search(_:collection:)` lists admitted motifs with a ready reference, in provider order and then manifest
order, without reading files. `preview(_:)` resolves the motif's preview variant for a picker.

`MediaPicker` holds one window's picker state over a shared registry: `MediaCategory` groups provider
IDs (for example stickers and illustrations), with collection, query, results and the chosen reference.
Categories whose provider isn't linked are hidden. Choosing changes nothing until the host stores the
reference in the document; the style draft and its undo history never contain motifs.

## Changes from the first version

- New optional fields on references, items and variants; new `MediaStatus`.
- New availability cases. Exhaustive `switch` statements over `MediaAvailability` must add them.
- A file whose bytes differ from the manifest now reports `digestMismatch(file)` instead of
  `fileUnverified(file)`; a missing file reports `fileMissing(file)`.
- New `select`, `search`, `preview`, `admitting`, `maximumBytes`, `validate`; `MediaProvider` gains
  `catalogRevision` and `problem(_:_:)` with default implementations.
