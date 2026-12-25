// SPDX-License-Identifier: Apache-2.0
// Writes one folder per case with theme.sty, page.sty and main.tex. The sample uses every element of
// Docs/LaTeXElements.md, and its quote, code, list and table run over a page break.
import DocumentStyles
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("usage: latex-theme <out-dir>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

// Scripts/check-latex-theme.py looks for these fonts and colors.
let theme = try ResolvedTheme(
    StyleTheme(
        name: "Check",
        fonts: [
            ThemeFont(id: "font/text", label: "Text", family: "DejaVu Sans", fallback: .sansSerif),
            ThemeFont(id: "font/heading", label: "Heading", family: "Liberation Serif", fallback: .serif),
            ThemeFont(id: "font/code", label: "Code", family: "Liberation Mono", fallback: .monospace),
            ThemeFont(id: "font/none", label: "Missing", family: "No Such Font_1", fallback: .serif),
        ],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#FBFAF7", dark: "#101818"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#22302F", dark: "#E6ECEB"),
            ThemeColor(id: "color/accent", label: "Accent", light: "#0B5C63", dark: "#6CC5CC"),
            ThemeColor(id: "color/keyword", label: "Keyword", light: "#A00060", dark: "#FF90D0"),
            ThemeColor(id: "color/title", label: "Title", light: "#5030A0", dark: "#C0B0FF"),
        ],
        surfaces: [
            ThemeSurface(id: "surface/quote", label: "Quote", light: "#D5E8E6", dark: "#18403F"),
            ThemeSurface(id: "surface/code", label: "Code", light: "#E9E4D8", dark: "#33302A"),
            ThemeSurface(
                id: "surface/alert", label: "Alert", light: "#CFE3E2", lightSecondary: "#FBFAF7", dark: "#18302F",
                darkSecondary: "#101818"),
        ],
        scales: [
            ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
            ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 3),
            ThemeScale(id: "scale/pad", label: "Padding", kind: .spacing, value: 12),
        ],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/text", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ThemeRoleStyle(
                role: .h1, fontRef: "font/heading", foregroundRef: "color/accent", text: .init(weight: .semibold)),
            ThemeRoleStyle(role: .h3, fontRef: "font/none"),
            ThemeRoleStyle(role: .strong, foregroundRef: "color/accent", text: .init(weight: .medium)),
            ThemeRoleStyle(
                role: .quote, surfaceRef: "surface/quote",
                box: .init(
                    paddingInline: .token("scale/pad"),
                    borderStart: .line(width: "scale/line", color: "color/accent", style: .solid))),
            ThemeRoleStyle(
                role: .code, fontRef: "font/code", surfaceRef: "surface/code", box: .init(radius: .token("scale/pad"))),
            ThemeRoleStyle(role: .codeKeyword, foregroundRef: "color/keyword", text: .init(weight: .bold)),
            ThemeRoleStyle(role: .codeComment, text: .init(slant: .italic)),
            ThemeRoleStyle(role: .inlineCode, fontRef: "font/code", surfaceRef: "surface/code"),
            ThemeRoleStyle(role: .alertWarning, surfaceRef: "surface/alert"),
            ThemeRoleStyle(role: .tableHeaderRow, surfaceRef: "surface/quote"),
            ThemeRoleStyle(role: .checkedMarker, foregroundRef: "color/accent"),
            ThemeRoleStyle(role: .orderedMarker, marker: .lowerRoman),
            ThemeRoleStyle(role: .documentTitle, foregroundRef: "color/title", layout: .init(alignment: .center)),
            ThemeRoleStyle(role: .documentSubtitle, layout: .init(alignment: .center)),
            ThemeRoleStyle(
                role: .documentByline, layout: .init(alignment: .center, after: .token("scale/pad"))),
            ThemeRoleStyle(role: .contentsTitle, foregroundRef: "color/title"),
            ThemeRoleStyle(role: .contentsChapter, foregroundRef: "color/title"),
            ThemeRoleStyle(role: .contentsEntry, layout: .init(indent: .token("scale/pad"))),
        ]))

func repeated(_ count: Int, _ line: (Int) -> String) -> String { (1...count).map(line).joined(separator: "\n") }

let body = #"""
    \section{Title \emph{one} with \doccode{code}}
    Text with \textbf{strong}, \emph{emphasis}, \sout{struck} and \doccode{let x} words, a \href{https://example.org}{link} and \docmath{a^2+b^2}.\footnote{Note below.}
    \subsection{Level two}
    \subsubsection{Level three}
    \paragraph{Level four}
    \subparagraph{Level five}
    \subsubparagraph{Level six}
    Text after the headings.

    \begin{quote}
    \#(repeated(30) { "Quote \($0).\n" })
    \end{quote}

    \#(["note", "tip", "important", "warning", "caution"].map { "\\begin{docalert}{\($0)}{Kind \($0)}\nAlert text.\n\\end{docalert}\n" }.joined(separator: "\n"))
    \begin{verbatim}
    \#(repeated(60) { "code \($0) { \\x % # }" })
    \end{verbatim}

    \begin{verbatim}[commandchars=\\\{\}]
    \#(repeated(9) { "\\doccodekeyword{function} name\($0) = \\{ \\doccodecomment{// remark\\textbackslash{}\($0)} \\}" })
    \end{verbatim}

    \begin{enumerate}
    \#(repeated(30) { "\\item Entry \($0)" })
    \begin{itemize}
    \item Inner
    \begin{doctaskitem}{1} Done \end{doctaskitem}
    \begin{doctaskitem}{0} Open \end{doctaskitem}
    \end{itemize}
    \end{enumerate}

    \docrule

    \begin{doctable}
    \begin{longtable}{lr}
    \toprule
    \docheaderrow \dochead{Name} & \dochead{Number} \\
    \midrule
    \endhead
    \#(repeated(50) { "\\docbodyrow \\doccell{Row \($0)} & \\doccell{\($0)} \\\\" })
    \bottomrule
    \end{longtable}
    \end{doctable}

    \begin{docfigure}{math}
    \[ \int_0^1 x^2\,dx \]
    \end{docfigure}

    \begin{docfigure}{image}
    \rule{4cm}{1cm}
    \doccaption{Caption image}
    \end{docfigure}

    \begin{docfigure}{diagram}
    \rule{4cm}{1cm}
    \end{docfigure}

    \begin{figure}[h]
    \centering\rule{4cm}{1cm}
    \caption{Caption figure}
    \end{figure}

    Last words.

    """#

for (name, first, mode) in [
    ("light", LaTeXPageProjector.FirstHeading.section, ThemeMode.light), ("dark", .section, .dark),
    ("chapter", .chapter, .light),
] {
    let folder = out.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var text = body
    if first == .chapter {
        // Level 1 is a chapter, so every other level moves up by one command.
        for (from, to) in [
            ("section", "chapter"), ("subsection", "section"), ("subsubsection", "subsection"),
            ("paragraph", "subsubsection"), ("subparagraph", "paragraph"), ("subsubparagraph", "subparagraph"),
        ] {
            text = text.replacingOccurrences(of: "\\\(from){", with: "\\\(to){")
        }
    }
    let document = [
        "\\documentclass{\(first == .chapter ? "report" : "article")}",
        "\\usepackage{amsmath,amssymb,graphicx}",
        "\\usepackage[normalem]{ulem}",
        "\\usepackage{hyperref}",
        LaTeXThemeProjector.importLines(mode: mode)
            + LaTeXPageProjector.importLines(info: .init(title: "Check"), mode: mode, firstHeading: first),
        "\\title{Sample title in \\emph{words}}\\subtitle{Sample subtitle}\\author{Ada Example \\and Bo Sample}\\date{25 December}",
        "\\begin{document}", "\\maketitle", "\\tableofcontents", text + "\\end{document}\n",
    ].joined(separator: "\n")
    for (file, content) in [
        ("theme.sty", LaTeXThemeProjector.package(for: theme, firstHeading: first).source),
        ("page.sty", try LaTeXPageProjector.package(for: BuiltinPageStyles.a4Report, theme: theme).source),
        ("main.tex", document),
    ] {
        try Data(content.utf8).write(to: folder.appendingPathComponent(file))
    }
}
