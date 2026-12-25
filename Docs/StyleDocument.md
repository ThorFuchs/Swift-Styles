# One style in one file

```swift
let style = try StyleDocument.open(Data(contentsOf: url))    // Petrol.styledoc
let compiled = try style.compile()                           // theme, both modes, findings
let css = CSSThemeProjector.stylesheet(for: compiled.resolved, mode: .light)
```

`StyleDocument` in `DocumentStyleTokens` holds a complete style: the design tokens, fonts, surfaces and styles that the studios edit, and the [page styles](PageStyle.md) that belong to it. The theme is computed from it, so there is nothing to keep in step. The file is JSON with the extension `styledoc`.

| Field | Content |
| --- | --- |
| `format` | `swift-styles.styledoc/1` |
| `id` | A UUID that stays through renaming, editing and passing on. |
| `revision` | Counts up with each save. |
| `name`, `summary`, `category` | What a person sees. |
| `basedOn` | ID and revision of the style this one was copied from. |
| `tokens` | A DTCG 2025.10 resolver document with a `mode` modifier for light and dark. |
| `resources` | Fonts, tiles, backgrounds, lines and palettes. |
| `styles` | The styles, and which part of a document uses which. |
| `history` | The content digests of the last 32 saved versions, oldest first. |
| `pageStyles`, `pageStyle` | Page styles, and the ID of the one documents start with. |

- Fonts and images are named, never embedded. The file has no address to load them from.
- Fields that this version doesn't know stay in the file. Inside a page style they don't; a page style from a later format is refused.
- A file from a later format is refused with `newerFormat` and left alone. So is a style with errors.
- The same style always gives the same bytes. `contentDigest()` leaves out the revision and the history.

## Older files

`StyleDocument.open(_:)` also takes

- a theme (`StyleTheme`, formats 1 to 8). Every resource becomes a token and every role a style of its own. The computed theme styles a document exactly as the original. A color that stands for another one stays an alias in the tokens, and the computed theme holds its value. A personal theme keeps its ID and revision, a built-in one gives a new style based on it.
- a project exported from Style Studio (`swift-styles.project-file/1`). It has no ID, so the ID comes from its content: the same file always gives the same one.

The original is only read. An app that still works with themes gets one from `theme()`.

## A folder of styles

`StyleDocumentLibrary` keeps one file per style.

```swift
let library = StyleDocumentLibrary(root: folder)
var style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))   // revision 1
style.name = "Reports"
style = try library.save(style)                      // rename: same ID, revision 2
let copy = try library.save(style.customizedCopy())  // duplicate: new ID, basedOn
try library.remove(copy.id)

switch try library.compare(received) {               // a style from another app
case .newer(let revision): …                         // offer it
default: …
}
try library.add(received, replacing: true)           // keeps its ID and revision
```

- `save` refuses with `revisionConflict` if someone else saved the style since it was opened, and never overwrites a file it can't read.
- Nothing is updated on its own. `newer` means that the received style was made from the version in the folder: its `history` contains that version's digest. If neither comes from the other, the answer is `diverged`, whatever the revisions say, and taking one loses the changes of the other. A version more than 32 saves away counts as `diverged` too. A theme has no history, so a changed theme with the ID of a stored style is `diverged` as well.
- An app that writes style files itself calls `style.nextRevision(after: previous)` before each save. It counts the revision up and keeps the history.
- An app keeps its own folder and its own copy of each style a document uses. Apps that share a container can use a second folder together. The style of a document must not depend on it.
- The check and the write are two steps. Apps that save the same style in the same moment need a file coordinator around `save`.

`StyleStudioModel(styles:style:)` opens Style Studio on a style of a folder. `StyleProjectDraft(sources: style.sources, baseRevision: style.revision)` gives the same edits without a window.

## All properties

The style sheet inside the file has the format `swift-styles.stylesheet/2`. Beside the properties of `/1` a style can set `size`, `leading`, `measure`, `weight`, `slant`, `decoration`, `alignment`, `firstLineIndent`, `indent`, `itemSpacing`, `markerPosition`, `marker` and `palette`, so it covers everything a theme can say.

- `size`, `leading` and `weight` win over the parts of `typography`, from any style in the chain.
- `resources` can name a font family without a file (`families`), a background color or gradient (`fills`), a line from a width and a color token (`borders`) and the colors of data series (`palettes`).
- `library` lists resources that the theme holds although no style uses them. Targets read some by name, such as `color/accent` and `scale/leading`.
- `targets.css.units` = `source` keeps `px` and `rem` as the tokens have them. Without it every length becomes rem, as before.

A project in format `/1` reads and compiles as before. Style Studio writes `/2` once an edit needs it, and releases before 0.8.0 refuse such a project instead of dropping what they don't know.
