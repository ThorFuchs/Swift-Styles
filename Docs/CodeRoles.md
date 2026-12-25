# Words of a code block

The role `code` sets a code block as a whole: font, ink, size, surface and box. Five more roles say what single words do differently.

| Role | Words |
| --- | --- |
| `code.keyword` | Words of the language: `let`, `return`, `class` |
| `code.string` | Text in quotes |
| `code.number` | Numbers and fixed values: `42`, `true`, `null` |
| `code.comment` | Comments |
| `code.name` | Names of functions and types, tags and attributes |

Each role takes `foreground`, `weight` and `slant`. It has no font and no size, because another width would move the columns.

```swift
ThemeRoleStyle(role: .codeKeyword, foregroundRef: "color/accent", text: .init(weight: .bold)),
ThemeRoleStyle(role: .codeComment, foregroundRef: "color/muted", text: .init(slant: .italic)),
```

- A property that a role doesn't set follows `code`. The resolver fills in no default.
- The contrast check compares each color with the surface of `code`, or with the paper if it has none.
- Inline code stays in one color, except in Typst when it names a language.

## Who finds the words

Typst does it itself. For the other targets the program that writes the document finds the words and marks them:

| Target | Mark |
| --- | --- |
| CSS | `<span class="code-keyword">` inside `pre` |
| Typst | None. The theme module gives `raw` a color theme of its own. |
| LaTeX | `\doccodekeyword{…}`, see [LaTeX elements](LaTeXElements.md) |
| Word, OpenDocument | The character style `CodeKeyword`, see [Word and OpenDocument](OfficeElements.md) |

The names for the other roles end in `string`, `number`, `comment` and `name` in the same way. `DocumentStyleRole.codeToken` returns that word. Code without marks shows in the color of `code`.

## Theme format 7

A theme that sets one of the roles needs format 7. All other themes keep their format and their `styleIdentity`. Releases before 0.4 can't read a theme with format 7.

`DocumentStyleRole` has five new cases. A `switch` over it without `default` needs them.

## Limits

- As soon as a theme sets one of the roles, Typst's own code colors are gone. Words without a role get the color of `code`. A theme that sets none keeps Typst's colors.
- Typst and other highlighters divide words differently. `true` is a keyword in Typst's Swift grammar and a number in its JSON grammar.
- Typst knows regular and bold words in code. Semibold becomes bold and medium becomes regular.
