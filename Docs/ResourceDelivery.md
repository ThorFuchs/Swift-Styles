# Loading resources on demand

`ResourceDelivery` loads single packs, such as one font family, into a local store. It is optional:
no other product depends on it, and opening a document never uses the network.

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

Any static file server works. The provider lays out the files, for fonts with
`Tools/build_delivery_index.py export` in Swift-Fonts. Recommended headers:
`Cache-Control: public, max-age=31536000, immutable`, and gzip or Brotli compression, which clients
undo before the digest is checked.

## Check

```sh
Scripts/check-resource-delivery.sh <new work-dir>
```

Client 12 links no font pack. It loads two families from a local server, refuses missing, longer,
redirected and changed files, and reopens the store in a second process with the server stopped.
It uses Swift-Fonts at a commit until a release has `FontCatalog.adding(families:)`.

Not covered: a real remote server, background downloads and a user interface.
