# The font library

`FontLibrary` keeps a person's fonts for one app. `FontLibraryUI` shows them. Nothing is installed in Font Book.

```swift
let model = FontLibraryModel(application: "Reader", keychainService: "org.example.reader.google-fonts")

// A simple list, on every Apple platform:
FontLibraryView(model: model)

// The whole library as a window, on macOS:
Window("Fonts", id: "fonts") { FontLibraryStudio(model: model) }
```

## The window

`FontLibraryStudio` lists the library, the system's fonts, Google Fonts, favorites, collections and the newest fonts as rows
or cards. The inspector shows a specimen, styles, source and license. A double click opens glyphs, metrics and languages.
In a window under 1020 points the inspector is closed at first. ⌥⌘I or the toolbar button shows it in place of the sidebar.
Every window that uses the same `FontLibraryModel` shows the same library.

Pass `section:` and `family:` to open it in a certain place, and `note:` to say what your app does with the fonts.

## Families to load on demand

```swift
let loadable = LoadableFontsModel(
    library: model, index: index, folder: folder, source: try HTTPResourceSource(base: address), origin: "Reader Fonts")
FontLibraryStudio(model: model, loadable: loadable)
```

`index` lists the families, such as the delivery index of Swift-Fonts ([loading files on demand](ResourceDelivery.md)). Only
fonts under the SIL Open Font License are offered. The section stays hidden while there is no address and nothing is loaded.
Keep `origin` the same in later versions: loaded faces are recognized by it.

## Files

| In the library's folder | Content |
| --- | --- |
| `faces.json` | The faces |
| `organization.json` | Favorites, collections and when faces were added |
| `Assets` | Font files, named by their SHA-256 |
| `Licenses`, `Manifests` | License texts and receipts of Google Fonts |
| `MenuFonts` | Small fonts that show the names of Google Fonts families |

`faces.json` has the format it had before favorites and collections. A file that can't be read is kept as
`<name>.unreadable` before a change replaces it.

## Moving an app's own records

An app that kept its records elsewhere, such as in SwiftData, but used the same folder for font files takes them over once:

```swift
var index = FontLibraryIndex(store: store)
if !FileManager.default.fileExists(atPath: index.url.path) {
    let missing = try index.adopt(faces, organization: FontOrganization(favorites: ids, collections: groups, addedAt: dates))
}
```

`adopt` checks each file against its digest and returns the records it left out. It never changes the app's own records, and
it writes `faces.json` last, so an interrupted move is repeated.
