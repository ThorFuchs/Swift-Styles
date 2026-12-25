# A theme in LaTeX

```swift
let theme = LaTeXThemeProjector.package(for: resolved, firstHeading: .section)  // theme.sty
let preamble = LaTeXThemeProjector.importLines(mode: .dark)
```

```latex
\documentclass{article}
\usepackage{amsmath,amssymb,graphicx}
\usepackage[normalem]{ulem}
\usepackage{hyperref}
\usepackage{theme}
\docthemesetup{mode=dark}
\usepackage{page}      % the package of a page style, if there is one
\begin{document}
```

- The package is for LuaLaTeX and LaTeX 2022-06 or newer. It loads fontspec, lmodern, xcolor, colortbl, ragged2e, titlesec, enumitem, booktabs, longtable, titletoc (only for a theme that sets the entries of the contents), fvextra, lua-ul, caption and tcolorbox. In Debian and Ubuntu these are in `texlive-luatex`, `texlive-latex-extra`, `texlive-pictures` and `lmodern`. The packages that the document loads itself above also need `texlive-latex-recommended` and, for ulem, `texlive-plain-generic`.
- It holds both modes. `\docthemesetup{mode=light}` and `{mode=dark}` belong in the preamble.
- It says nothing about paper and margins. These come from the class or from the [page style](PageStyle.md), which is loaded last.
- `firstHeading` says whether level 1 is `\section` or `\chapter`. With `.section`, level 6 is `\subsubparagraph`, which the package defines.
- Lengths are CSS pixels, 0.75 bp each.

## What changes by itself

Text, `\section` to `\subparagraph`, `\textbf`, `\emph`, `\sout`, `\href`, `\hyperref`, `quote`, `verbatim`, `itemize`, `enumerate`, `\footnote` and `\caption` follow the theme without a change to the document. `\maketitle` and `\tableofcontents` follow it if it sets the [roles for them](TitleAndContents.md).

## Commands of the package

LaTeX has no alerts, task boxes or inline code. A document writer uses these commands:

| Command | Element |
| --- | --- |
| `\doccode{…}` | Inline code. Special characters are escaped as in text. |
| `\doccodekeyword{…}`, `\doccodestring`, `\doccodenumber`, `\doccodecomment`, `\doccodename` | [Words of a code block](CodeRoles.md), see below. |
| `\doctitle{…}`, `\docsubtitle{…}`, `\docbyline{…}` | The [title block](TitleAndContents.md). `\subtitle{…}` gives `\maketitle` a subtitle if the theme sets one of its roles. |
| `\docmath{…}` | A formula in a line. |
| `\begin{docalert}{note}{Note}` | An alert: `note`, `tip`, `important`, `warning` or `caution`, then the title. |
| `\begin{doctaskitem}{1}` | A list item with a checked box, `{0}` with an empty one. `\doctask{1}` is the box alone. |
| `\docrule` | A thematic break. |
| `\begin{docfigure}{image}` | A picture, `{diagram}` a drawn diagram, `{math}` a displayed formula. |
| `\doccaption{…}` | A caption without a number, inside or after `docfigure`. |
| `\begin{doctable}` | Stands around a `longtable` or `tabular`. |
| `\docheaderrow`, `\docbodyrow` | Come first in a row. |
| `\dochead{…}`, `\doccell{…}` | The content of a cell. |

```latex
\begin{doctable}
\begin{longtable}{lr}
\toprule
\docheaderrow \dochead{Name} & \dochead{Number} \\
\midrule
\endhead
\docbodyrow \doccell{One} & \doccell{1} \\
\bottomrule
\end{longtable}
\end{doctable}
```

A `verbatim` environment prints commands as text. To mark words, the writer opens it with `commandchars`. In the code it then writes `\{` for `{`, `\}` for `}` and `\textbackslash{}` for a backslash:

```latex
\begin{verbatim}[commandchars=\\\{\}]
\doccodekeyword{func} run() \{ print(\doccodestring{"a\textbackslash{}n"}) \} \doccodecomment{// starts}
\end{verbatim}
```

A writer whose documents should also work without a theme gives each command a plain definition of its own with `\providecommand` after the theme.

## Limits

- LaTeX looks for fonts among the installed ones. For a missing font it writes a warning and uses its own serif, sans-serif or monospaced font.
- Medium and semibold need an installed face with that name, such as “Source Sans 3 SemiBold”. Otherwise medium is regular and semibold is bold.
- LaTeX has one gap between paragraphs, the larger of the space before and after.
- Rows and cells of a table show the first color of a gradient.
- Inline code with a background or border doesn't break across lines.
- Formulas keep the math font of the document. A theme that sets one gets a loss; see [What each target supports](TargetSupport.md).

`Scripts/check-latex-theme.sh <out-dir>` compiles a sample with client 14 in light, dark and with chapters. It checks that no text is missing across page breaks, that the fonts are the theme's and that each mode shows only its own colors. The package was checked with TeX Live 2023 only.
