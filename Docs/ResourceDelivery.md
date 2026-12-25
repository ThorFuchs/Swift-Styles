# Loading resources on demand

`ResourceDelivery` loads single packs, such as one font family, into a local store. Only
`DocumentStylesUI` uses it, for the Load button in Font Studio. Opening a document never uses the network.

```swift
import Fonts
import ResourceDelivery

let index = try ResourceIndex(data: Data(contentsOf: FontLibrary.deliveryIndex))
let store = ResourceStore(root: applicationSupport.appendingPathComponent("Resources"))
let pack = index.pack("gentium")!                  // show pack.title, pack.bytes, pack.license first

// Only after the person asked for it:
let installed = try await store.install(pack, provider: index.provider,
                                        from: HTTPResourceSource(base: hostSetting))

let catalog = try FontCatalog.bundled().adding(families: ["gentium": installed.directory])
let files = FontFileRoots(base: FontLibrary.directory, families: ["gentium": installed.directory])
```

## In Font Studio

`ResourceLoader` keeps the state of every pack (not installed, loading, installed, failed) and is observable.
Give it to the session model, and Font Studio offers the families that the app doesn't contain:

```swift
let loader = ResourceLoader(index: index, store: store, source: try HTTPResourceSource(base: hostSetting))
let fonts = FontSessionModel(studio: studio, files: FontFileRoots(base: FontLibrary.directory), delivery: loader)
```

- **Discover** shows size and license with a Load button, then progress, Cancel and Remove.
- **Use** lists fonts that the style binds and this device lacks, with a Load button if the index has the exact files.
- With `source: nil`, installed families keep working and Font Studio says that no address is set up.
- Removing a family withdraws its faces from the session. Styles keep their bindings, and the family shows as missing.

A font that isn't loaded is never replaced in the style, and Font Studio registers no font with the system.
Pack IDs of the index must be the catalog's family IDs, as they are in Swift-Fonts.

## Rules

- **The index ships with the provider's package** (`resource-index/1`). Size, license and digests
  are known before anyone is contacted, and downloads are checked against it.
- **An address is fixed**: `<base>/files/<sha256>/<file name>`. Its content never changes. The base
  is a host setting. Styles and documents store digests, never an address.
- **All or nothing.** A pack appears only when every file has the announced size and digest. Failed
  and cancelled installations leave nothing behind.
- **Old versions stay.** Each content version has its own folder. `ResourceStore.file(sha256:)` finds
  bytes a stored binding names even if the current catalogue has newer ones.
- **Nothing is substituted.** A font that isn't loaded keeps its own state (`packNotLinked`).
- **`https` only**, except for this machine in tests. No cookies, no identifiers, no redirects. The
  server still sees the network address, so load only on request and say so in the host's privacy
  notes. Don't put these addresses into exported HTML by default; embed or enclose the file.

The files are the provider's unchanged originals. Native text registers them from
`InstalledPack.directory`; Typst takes that folder as a font path; HTML and EPUB exports copy them
together with the license files, which every pack contains (`role: "notice"`).

## Serving files

Any static file server works, and one can hold the files of several providers: every address contains
a digest, so they can't collide, and a host sets one base for all. The provider lays out the files, for fonts with
`Tools/build_delivery_index.py export` in Swift-Fonts. Recommended headers:
`Cache-Control: public, max-age=31536000, immutable`, and gzip or Brotli compression, which clients
undo before the digest is checked.

## Check

```sh
Scripts/check-resource-delivery.sh <new work-dir>
```

Client 13 links no font pack. It loads two families from a local server, refuses missing, longer,
redirected and changed files, and reopens the store in a second process with the server stopped.

Not covered: a real remote server and background downloads. `Clients/6-StudioUI` builds the Font Studio
views on macOS.
