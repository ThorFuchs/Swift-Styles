import Foundation

/// A part of a page style that a target drops or shows in another way.
public struct PageTargetLoss: Equatable, Hashable, Sendable {
    /// The part, by its key in the JSON of the page style, or the theme's
    /// role, such as `watermark` or `page.number`.
    public let part: String
    /// What happens instead, in English.
    public let reason: String

    public init(part: String, reason: String) {
        self.part = part
        self.reason = reason
    }
}

/// A page style as a LaTeX package.
public struct LaTeXPagePackage: Equatable, Sendable {
    /// The package's source, a `.sty` file.
    public let source: String
    /// The families the package names. LaTeX looks for them when it runs and
    /// uses the document's own font for one it doesn't find.
    public let families: [String]
    /// What LaTeX shows differently.
    public let losses: [PageTargetLoss]
    /// What the pages can't show as the theme says.
    public let diagnostics: [ThemeDiagnostic]
}

/// Turns a page style into a LaTeX package for LuaLaTeX:
///
/// ```latex
/// \documentclass{article}
/// \usepackage{page}
/// \pagestylesetup{title={Handbook}}
/// \begin{document}
/// \begin{pagestylecover}\Huge Handbook\end{pagestylecover}
/// \section{Basics}
/// \begin{pagestylelandscape}…\end{pagestylelandscape}
/// \begin{pagestyleindex}[chapter]\section{Index}…\end{pagestyleindex}
/// ```
///
/// The package only knows pages. Text, headings and lists are up to the
/// document or to a package loaded before this one. The cover is optional and
/// comes first. `pagestylelandscape` and `pagestyleindex` hold a part of the
/// document on pages of its own, and `chapter` says that it starts with the
/// heading of a chapter. Titles in the header and the page count come from the previous
/// run, so a document needs two.
public enum LaTeXPageProjector {
    /// The sectioning command of the document's level 1 headings.
    public enum FirstHeading: String, CaseIterable, Sendable {
        /// `\chapter`, in classes such as `report` and `book`.
        case chapter
        /// `\section`, in every class.
        case section
    }

    /// The lines that load a package `name` from the same folder. They belong
    /// in the preamble, after the package of the theme.
    public static func importLines(
        name: String = "page", info: PageDocumentInfo = .init(), mode: ThemeMode = .light,
        firstHeading: FirstHeading = .section
    ) -> String {
        var keys: [String] = []
        if mode == .dark { keys.append("mode=dark") }
        if let title = info.title { keys.append("title={\(escaped(title))}") }
        if let author = info.author { keys.append("author={\(escaped(author))}") }
        if let date = info.date { keys.append("date={\(escaped(date))}") }
        let level = info.chapterLevel - (firstHeading == .chapter ? 1 : 0)
        if level != 1 { keys.append("chapter-level=\(level)") }
        let setup = keys.isEmpty ? "" : "\\pagestylesetup{\(keys.joined(separator: ", "))}\n"
        return "\\usepackage{\(name)}\n" + setup
    }

    /// The package of a page style with the look a theme gives it.
    public static func package(
        for style: PageStyle, theme: ResolvedTheme, name: String = "page", generator: String = "Swift-Styles"
    ) throws -> LaTeXPagePackage {
        let style = try style.validated()
        var writer = Writer(
            style: style.untrimmed, sections: PageSection.allCases.map { ($0, style.style(of: $0).untrimmed) }, theme: theme, name: name, generator: generator)
        return writer.write()
    }

    private struct Writer {
        /// The style with pages as large as the sheet before the cut.
        let style: PageStyle
        let sections: [(PageSection, PageStyle)]
        let theme: ResolvedTheme
        let name: String
        let generator: String
        var lines: [String] = []
        var families: [String] = []
        var losses: [PageTargetLoss] = []

        mutating func write() -> LaTeXPagePackage {
            let palette = PagePalette(style: style, theme: theme)
            lines = [
                "% Page style “\(comment(style.name))”, revision \(style.revision), made by \(comment(generator)).",
                "% Applying a page style again replaces this file.",
                "\\NeedsTeXFormat{LaTeX2e}[2022/06/01]",
                "\\ProvidesPackage{\(comment(name))}",
                "\\RequirePackage{iftex}",
                "\\RequireLuaTeX",
                "\\RequirePackage{fontspec}",
                "\\RequirePackage{xcolor}",
                "\\RequirePackage{graphicx}",
                "\\RequirePackage{geometry}",
            ]
            if ([style] + sections.map(\.1)).contains(where: { $0.columns.count > 2 }) {
                lines.append("\\RequirePackage{multicol}")
            }
            lines.append("")
            for mode in ThemeMode.allCases {
                for (name, color) in palette.colors(theme.mode(mode)) {
                    lines.append("\\definecolor{pagestyle-\(mode == .light ? "light" : "dark")-\(name)}{HTML}{\(color.hex.dropFirst())}")
                }
            }
            geometry()
            lines += ["", LaTeXPageProjector.helpers]
            for role in [DocumentStyleRole.pageHeader, .pageFooter, .pageNumber, .pageWatermark] { font(role) }
            running("header", base: style.header, opener: style.opener.header, blank: style.blank.header)
            running("footer", base: style.footer, opener: style.opener.footer, blank: style.blank.footer)
            watermarks()
            cover()
            chapters()
            layouts()
            return LaTeXPagePackage(
                source: lines.joined(separator: "\n") + "\n\\endinput\n", families: families, losses: losses,
                diagnostics: palette.diagnostics())
        }

        /// The header hangs from its last baseline and the footer from the
        /// top of its capitals, as in the Typst module, so both boxes are
        /// empty for LaTeX and the gaps are exact.
        mutating func geometry() {
            let size = style.pageSize
            let margins = style.margins
            let sides =
                if style.sides == .double {
                    style.binding == .left ? ("inner", "outer") : ("outer", "inner")
                } else {
                    style.binding == .left ? ("left", "right") : ("right", "left")
                }
            lines += [
                "",
                "\\geometry{reset, paperwidth=\(length(size.width)), paperheight=\(length(size.height)),",
                "  top=\(length(margins.top)), bottom=\(length(margins.bottom)), "
                    + "\(sides.0)=\(length(margins.inside)), \(sides.1)=\(length(margins.outside)),",
                "  headheight=0pt, headsep=\(length(style.headerGap)), footskip=\(length(style.footerGap)), "
                    + "twoside=\(style.sides == .double), twocolumn=\(style.columns.count == 2), "
                    + "columnsep=\(length(style.columns.gap))}",
                "\\raggedbottom",
                "\\pagenumbering{\(numbering)}",
                "\\setcounter{page}{\(style.numbering.start)}",
            ]
        }

        /// A command that switches to the font of a role. A page number
        /// inherits from the header or footer around it.
        mutating func font(_ role: DocumentStyleRole) {
            let look = theme.light.style(for: role)
            let command = "\\pagestyle@font@\(role.rawValue.dropFirst("page.".count))"
            var body = role == .pageNumber ? "" : "\\normalfont"
            if let font = look.font ?? (role == .pageNumber ? nil : theme.light.style(for: .body).font) {
                let fallback =
                    switch font.generic {
                    case .serif: "\\normalfont"
                    case .sansSerif: "\\normalfont\\sffamily"
                    case .monospace: "\\normalfont\\ttfamily"
                    }
                if font.isSystem {
                    body = fallback
                } else {
                    let family = LaTeXPageProjector.fontName(font.family)
                    let known = families.firstIndex(of: font.family)
                    let letter = Character(UnicodeScalar(UInt8(97 + (known ?? families.count))))
                    if known == nil {
                        families.append(font.family)
                        lines += [
                            "\\IfFontExistsTF{\(family)}{\\newfontfamily\\pagestyle@family@\(letter){\(family)}}{%",
                            "  \\PackageWarningNoLine{\(comment(name))}{The font \(family) isn't installed}%",
                            "  \\newcommand\\pagestyle@family@\(letter){\(fallback)}}",
                        ]
                    }
                    body = "\\pagestyle@family@\(letter)"
                }
            }
            if let size = look.size {
                body += "\\fontsize{\(number(size.points))bp}{\(number(size.points * 1.2))bp}\\selectfont"
            }
            switch look.text.weight {
            case nil: break
            case .normal: body += "\\mdseries"
            case .medium:
                body += "\\mdseries"
                losses.append(.init(part: role.rawValue, reason: "The package writes a medium weight as regular."))
            case .semibold:
                body += "\\bfseries"
                losses.append(.init(part: role.rawValue, reason: "The package writes a semibold weight as bold."))
            case .bold, .bolder: body += "\\bfseries"
            }
            switch look.text.slant {
            case nil: break
            case .normal: body += "\\upshape"
            case .italic: body += "\\itshape"
            }
            lines.append("\\newcommand\(command){\(body)}")
        }

        mutating func running(
            _ name: String, base: PageRunningText?, opener: PageField<PageRunningText>,
            blank: PageField<PageRunningText>
        ) {
            for (kind, text) in [("text", base), ("opener", opener.resolved(base)), ("blank", blank.resolved(base))] {
                guard let text, !text.contents.isEmpty else { continue }
                let recto = band(text.recto, in: name, page: 1)
                let body =
                    style.sides == .double
                    ? "\\ifpagestyle@verso\(band(text.verso ?? text.recto, in: name, page: 2))\\else\(recto)\\fi" : recto
                lines.append("\\@namedef{pagestyle@\(name)@\(kind)}{\(body)}")
            }
        }

        func band(_ band: PageBand, in name: String, page: Int) -> String {
            let places =
                style.bindsRight(page: page)
                ? [band.outside, band.center, band.inside] : [band.inside, band.center, band.outside]
            return "\\pagestyle@band"
                + places.map { place in
                    "{\(place.map { part($0, in: name) }.joined())}"
                }.joined()
        }

        func part(_ content: PageContent, in name: String) -> String {
            switch content {
            case .documentTitle: "\\pagestyle@title{}"
            case .author: "\\pagestyle@author{}"
            case .date: "\\pagestyle@date{}"
            case .chapterTitle: "\\pagestyle@chaptertitle{}"
            case .sectionTitle: "\\pagestyle@sectiontitle{}"
            case .pageNumber: "\\pagestyle@number{\(name)}{\\thepage}"
            case .pageCount: "\\pagestyle@number{\(name)}{\\pagestyle@last}"
            case .text(let words): LaTeXPageProjector.escaped(words)
            }
        }

        /// The color of the paper is known, so the watermark is mixed with it
        /// and needs no transparency.
        mutating func watermarks() {
            let size = theme.light.style(for: .pageWatermark).size
            for (kind, watermark) in [
                ("text", style.watermark), ("opener", style.opener.watermark.resolved(style.watermark)),
                ("blank", style.blank.watermark.resolved(style.watermark)),
            ] {
                guard let watermark else { continue }
                let words = LaTeXPageProjector.escaped(watermark.text)
                let mark =
                    if let size {
                        "\\fontsize{\(number(size.points))bp}{0pt}\\selectfont \(words)"
                    } else {
                        "\\resizebox{.7\\dimexpr\\paperwidth-\(number(2 * style.bleed.points))bp\\relax}{!}{\\fontsize{100bp}{0pt}\\selectfont \(words)}"
                    }
                lines.append(
                    "\\@namedef{pagestyle@watermark@\(kind)}"
                        + "{\\pagestyle@mark{\(number(watermark.opacity * 100))}{\(number(watermark.angle))}{\(mark)}}")
            }
        }

        /// The cover stands on an ordinary page. Its own margins shift it.
        mutating func cover() {
            let page = style.margins
            let cover = style.cover.margins ?? page
            let size = style.pageSize
            let right = style.bindsRight(page: 1)
            let shift = (right ? cover.outside : cover.inside).points - (right ? page.outside : page.inside).points
            lines += [
                "\\newcommand\\pagestyle@coverx{\(number(shift))bp}",
                "\\newcommand\\pagestyle@covery{\(number(cover.top.points - page.top.points))bp}",
                "\\newcommand\\pagestyle@coverwidth"
                    + "{\(number(size.width.points - cover.inside.points - cover.outside.points))bp}",
                "\\newcommand\\pagestyle@coverheight"
                    + "{\(number(size.height.points - cover.top.points - cover.bottom.points))bp}",
            ]
        }

        mutating func chapters() {
            if style.chapterStart == .recto { lines.append("\\pagestyle@rectotrue") }
            if style.chapterStart != .running {
                lines += [
                    "\\newcommand\\pagestyle@chapter{\\pagestyle@open{opener}}",
                    "\\newcommand\\pagestyle@chapterbreak{\\pagestyle@break{opener}}",
                ]
            } else {
                lines += [
                    "\\newcommand\\pagestyle@chapter{}",
                    "\\newcommand\\pagestyle@chapterbreak{\\par\\pagestyle@endcolumns\\clearpage}",
                ]
            }
        }

        /// The pages of the sections, and of the text to return to them.
        mutating func layouts() {
            for (name, style) in [("base", style)] + sections.map({ ($0.0.rawValue, $0.1) }) {
                let size = style.pageSize
                let area = style.textArea(page: 1)
                let count = style.columns.count
                let columns =
                    count > 2
                    ? "{\\setlength\\multicolsep{0pt}\\begin{multicols*}{\(count)}\\raggedcolumns\\global\\pagestyle@columnstrue}"
                        + "{\\ifpagestyle@columns\\end{multicols*}\\global\\pagestyle@columnsfalse\\fi}"
                    : "{}{}"
                let trim = style.bleed.points
                let (width, height) = (size.width.points, size.height.points)
                let boxes =
                    trim == 0
                    ? ""
                    : "/TrimBox [\(number(trim)) \(number(trim)) \(number(width - trim)) \(number(height - trim))] "
                        + "/BleedBox [0 0 \(number(width)) \(number(height))]"
                lines += [
                    "\\@namedef{pagestyle@layout@\(name)}{%",
                    "  \\pagestyle@layout{\(length(size.width))}{\(length(size.height))}{\(number(area.width))bp}"
                        + "{\(number(area.height))bp}{\(length(style.margins.top))}"
                        + "{\(number(area.x))bp}{\(number(style.textArea(page: 2).x))bp}{\(length(style.columns.gap))}"
                        + "{\(count == 2 ? "\\twocolumn" : "\\onecolumn")}%",
                    "  \\pagestyle@layoutcolumns\(columns)%",
                    "  \\global\\pdfvariable pageattr{\(boxes)}}",
                ]
            }
        }

        var numbering: String {
            switch style.numbering.style {
            case .arabic: "arabic"
            case .lowerRoman: "roman"
            case .upperRoman: "Roman"
            }
        }

        /// TeX's own point is 1/72.27 inch; `bp` is the point of a page style.
        func length(_ length: PageLength) -> String {
            number(length.value) + (length.unit == .pt ? "bp" : length.unit.rawValue)
        }
        func number(_ value: Double) -> String { TypstThemeProjector.number(value) }
        func comment(_ text: String) -> String { text.filter { !$0.isNewline } }
    }

    /// A family as fontspec takes it. A name isn't text, so `_` and `&` stay as they are. TeX can't read
    /// the characters left out here, and no font has them in its name.
    static func fontName(_ family: String) -> String {
        family.filter { !"\\{}%#".contains($0) && !$0.isNewline }
    }

    /// Words that LaTeX prints as they are. No character can start a command
    /// or join its neighbor to another character, as `--` would.
    static func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\textbackslash{}"
            case "{", "}", "$", "&", "#", "_", "%": result += "\\\(scalar)"
            case "^": result += "\\textasciicircum{}"
            case "~": result += "\\textasciitilde{}"
            case "\"": result += "\\textquotedbl{}"
            case "'": result += "\\textquotesingle{}"
            case "`": result += "\\textasciigrave{}"
            case "-", "<", ">", ",", "!", "?": result += "\(scalar)\\kern0pt{}"
            case _ where scalar.properties.generalCategory == .control || scalar.value == 0x2028 || scalar.value == 0x2029:
                result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// What every package has: the kind and side of a page, the running
    /// titles, the backgrounds, the cover and the chapters.
    private static let helpers = #"""
        \newcommand\pagestyle@mode{light}
        \newcommand\pagestyle@title{}
        \newcommand\pagestyle@author{}
        \newcommand\pagestyle@date{}
        \newcommand\pagestyle@level{1}
        \define@key{pagestyle}{mode}{\renewcommand\pagestyle@mode{#1}}
        \define@key{pagestyle}{title}{\renewcommand\pagestyle@title{#1}}
        \define@key{pagestyle}{author}{\renewcommand\pagestyle@author{#1}}
        \define@key{pagestyle}{date}{\renewcommand\pagestyle@date{#1}}
        % The level of the headings that start chapters: 0 is \chapter, 1 is \section.
        \define@key{pagestyle}{chapter-level}{\renewcommand\pagestyle@level{#1}}
        \newcommand\pagestylesetup[1]{\setkeys{pagestyle}{#1}}

        \let\pagestyle@setcolor\color
        \newcommand\pagestyle@color[1]{\pagestyle@setcolor{pagestyle-\pagestyle@mode-#1}}

        % The kind of the page being filled: text, opener, blank or cover.
        \def\pagestyle@kind{text}
        \AddToHook{shipout/after}{\gdef\pagestyle@kind{text}}
        \AddToHook{shipout/before}{\pagestyle@advance}

        % Sides follow the sheet, not the number the page shows.
        \newif\ifpagestyle@verso
        \newif\ifpagestyle@recto
        \newcommand\pagestyle@side{%
          \ifodd\numexpr\ReadonlyShipoutCounter+1\relax
            \global\pagestyle@versofalse
            \global\oddsidemargin\pagestyle@rectomargin
            \global\evensidemargin\pagestyle@rectomargin
          \else
            \global\pagestyle@versotrue
            \global\oddsidemargin\pagestyle@versomargin
            \global\evensidemargin\pagestyle@versomargin
          \fi}

        % Three places. The outer two share what the middle leaves.
        \newsavebox\pagestyle@middle
        \newcommand\pagestyle@align{b}
        \newcommand\pagestyle@band[3]{%
          \sbox\pagestyle@middle{#2}%
          \setlength\@tempdima{.5\dimexpr\textwidth-\wd\pagestyle@middle\relax}%
          \hb@xt@\textwidth{%
            \parbox[\pagestyle@align]{\@tempdima}{\raggedright#1}\hss
            \usebox\pagestyle@middle\hss
            \parbox[\pagestyle@align]{\@tempdima}{\raggedleft#3}}}
        \newcommand\pagestyle@running[1]{%
          \ifcsname pagestyle@#1@\pagestyle@kind\endcsname
            \begingroup
            \csname pagestyle@font@#1\endcsname\pagestyle@color{#1}%
            \csname pagestyle@#1@\pagestyle@kind\endcsname
            \endgroup
          \fi}
        \newcommand\pagestyle@number[2]{{\pagestyle@font@number\pagestyle@color{#1-number}#2}}
        \def\ps@pagestyle{%
          \def\@oddhead{\raisebox{0pt}[0pt][0pt]{\pagestyle@running{header}}\hfil}%
          \def\@oddfoot{\renewcommand\pagestyle@align{t}\pagestyle@font@footer
            \raisebox{-\fontcharht\font`X}[0pt][0pt]{\pagestyle@running{footer}}\hfil}%
          \let\@evenhead\@oddhead\let\@evenfoot\@oddfoot
          \let\@mkboth\@gobbletwo}
        \let\ps@plain\ps@pagestyle
        \pagestyle{pagestyle}

        % The first heading of a level on the page, or the last one before it. The headings
        % come from the previous run, so the titles are right from the second run on.
        \newcommand\pagestyle@sheet{\the\numexpr\ReadonlyShipoutCounter+1\relax}
        \newcommand\pagestyle@chapternow{}
        \newcommand\pagestyle@sectionnow{}
        \newcommand\pagestyle@title@of[1]{%
          \ifcsname pagestyle@#1@\pagestyle@sheet\endcsname
            \csname pagestyle@#1@\pagestyle@sheet\endcsname
          \else
            \csname pagestyle@#1now\endcsname
          \fi}
        \newcommand\pagestyle@chaptertitle{\pagestyle@title@of{chapter}}
        \newcommand\pagestyle@sectiontitle{\pagestyle@title@of{section}}
        \newcommand\pagestyle@advance{% Runs after the header of the page is set.
          \ifcsname pagestyle@next@\pagestyle@sheet\endcsname\csname pagestyle@next@\pagestyle@sheet\endcsname\fi}
        % Level, page and title of a heading, read from the .aux file.
        \newcommand\pagestyleheading[3]{%
          \ifcsname pagestyle@next@#2\endcsname\else\global\@namedef{pagestyle@next@#2}{}\fi
          \ifnum#1=\pagestyle@level\relax
            \pagestyle@first{chapter}{#2}{#3}%
            \expandafter\g@addto@macro\csname pagestyle@next@#2\endcsname
              {\gdef\pagestyle@chapternow{#3}\gdef\pagestyle@sectionnow{}}%
          \else
            \pagestyle@first{section}{#2}{#3}%
            \expandafter\g@addto@macro\csname pagestyle@next@#2\endcsname{\gdef\pagestyle@sectionnow{#3}}%
          \fi}
        \newcommand\pagestyle@first[3]{%
          \ifcsname pagestyle@#1@#2\endcsname\else\global\@namedef{pagestyle@#1@#2}{#3}\fi}
        % Leaves the space after a heading as it is and allows no break in it.
        \newcommand\pagestyle@heading[2]{%
          \ifvmode
            \@tempskipa\lastskip\nobreak\vskip-\@tempskipa
            \pagestyle@write{#1}{#2}%
            \nobreak\vskip\@tempskipa
          \else
            \pagestyle@write{#1}{#2}%
          \fi}
        \newcommand\pagestyle@write[2]{%
          \protected@write\@auxout{\pagestyle@plainwords\let\pagestyle@shipped\relax}%
            {\string\pagestyleheading{#1}{\pagestyle@shipped}{#2}}}
        \newcommand\pagestyle@shipped{\the\ReadonlyShipoutCounter}
        \newcommand\pagestyle@plainwords{%
          \renewcommand\footnote[2][]{}\let\thanks\@gobble\let\label\@gobble\let\index\@gobble\let\\\space}

        \newcommand\pagestyle@mark[3]{%
          \put(.5\paperwidth,-.5\paperheight){\makebox(0,0){\rotatebox[origin=c]{#2}{%
            \pagestyle@font@watermark
            \pagestyle@setcolor{pagestyle-\pagestyle@mode-watermark!#1!pagestyle-\pagestyle@mode-\pagestyle@paper}%
            \raisebox{0pt}[\height][0pt]{#3}}}}}
        \newcommand\pagestyle@paper{\ifx\pagestyle@kind\pagestyle@textkind base\else\pagestyle@kind\fi}
        \def\pagestyle@textkind{text}
        \AddToHook{shipout/background}{%
          \put(0,-\paperheight){\pagestyle@color{\pagestyle@paper}\rule{\paperwidth}{\paperheight}}%
          \ifcsname pagestyle@watermark@\pagestyle@kind\endcsname
            \csname pagestyle@watermark@\pagestyle@kind\endcsname
          \fi}

        % Ends the page, leaves one empty if the next must be recto, and says what kind that is.
        \newif\ifpagestyle@columns
        \newcommand\pagestyle@begincolumns{}
        \newcommand\pagestyle@endcolumns{}
        \newcommand\pagestyle@open[1]{\pagestyle@break{#1}\pagestyle@begincolumns}
        \newcommand\pagestyle@break[1]{%
          \par\pagestyle@endcolumns\clearpage
          \ifpagestyle@recto\ifodd\ReadonlyShipoutCounter
            \gdef\pagestyle@kind{blank}\null\clearpage
          \fi\fi
          \gdef\pagestyle@kind{#1}}

        % Changes the pages from here on: paper, text area, top margin, left margins of recto and
        % verso, space between columns. The current page must be empty.
        \newcommand\pagestyle@layout[9]{%
          \global\paperwidth=#1\relax\global\paperheight=#2\relax
          \global\pagewidth\paperwidth\global\pageheight\paperheight
          \global\textwidth=#3\relax\global\textheight=#4\relax
          \global\topmargin=\dimexpr#5-1in-\headheight-\headsep\relax
          \xdef\pagestyle@rectomargin{\the\dimexpr#6-1in\relax}%
          \xdef\pagestyle@versomargin{\the\dimexpr#7-1in\relax}%
          \global\columnsep=#8\relax
          \global\@colht\textheight\global\@colroom\textheight\global\vsize\textheight
          #9\relax}
        \newcommand\pagestyle@layoutcolumns[2]{%
          \gdef\pagestyle@begincolumns{#1}\gdef\pagestyle@endcolumns{#2}}

        % A part with pages of its own. The page before it ends outside the group of the
        % environment, because columns that end there began outside it too.
        \newcommand\pagestyle@beginsection[2]{%
          \endgroup
          \def\@tempa{#2}\def\@tempb{chapter}%
          \ifx\@tempa\@tempb\pagestyle@chapterbreak\else\par\pagestyle@endcolumns\clearpage\fi
          \csname pagestyle@layout@#1\endcsname
          \begingroup\def\@currenvir{pagestyle#1}%
          \pagestyle@begincolumns\ignorespaces}
        \newcommand\pagestyle@endsection{%
          \par\pagestyle@endcolumns\clearpage\aftergroup\pagestyle@aftersection}
        \newcommand\pagestyle@aftersection{\csname pagestyle@layout@base\endcsname\pagestyle@begincolumns}
        \newenvironment{pagestylelandscape}[1][]{\pagestyle@beginsection{landscape}{#1}}{\pagestyle@endsection}
        \newenvironment{pagestyleindex}[1][]{\pagestyle@beginsection{index}{#1}}{\pagestyle@endsection}

        \newenvironment{pagestylecover}{%
          \par\pagestyle@endcolumns\clearpage
          \gdef\pagestyle@kind{cover}%
          \renewcommand\color[2][]{\ignorespaces}%
          \renewcommand\textcolor[3][]{##3}%
          \pagestyle@plainheadings
          \setbox\@tempboxa\hbox\bgroup
            \begin{minipage}[t][\pagestyle@coverheight][t]{\pagestyle@coverwidth}%
            \pagestyle@color{cover-text}\ignorespaces
        }{%
            \end{minipage}\egroup
          \vbox to\textheight{\vskip\pagestyle@covery\relax
            \hb@xt@\columnwidth{\hskip\pagestyle@coverx\relax\box\@tempboxa\hss}\vss}%
          \clearpage\aftergroup\pagestyle@aftercover}
        \newcommand\pagestyle@aftercover{\pagestyle@open{text}}

        % Headings keep the definition of the class or of a package and leave marks for the header.
        \newcommand\pagestyle@plainheadings{}
        \newcommand\pagestyle@wrap[2]{%
          \ifcsname #1\endcsname
            \expandafter\let\csname pagestyle@class@#1\expandafter\endcsname\csname #1\endcsname
            \expandafter\DeclareDocumentCommand\csname #1\endcsname{s o m}{%
              \ifnum#2=\pagestyle@level\relax\pagestyle@chapter\fi
              \IfBooleanTF{##1}{%
                \csname pagestyle@class@#1\endcsname*{##3}%
                \pagestyle@heading{#2}{##3}%
              }{%
                \IfNoValueTF{##2}{\csname pagestyle@class@#1\endcsname{##3}}%
                  {\csname pagestyle@class@#1\endcsname[##2]{##3}}%
                \pagestyle@numbered{#1}{#2}{\IfNoValueTF{##2}{##3}{##2}}%
              }}%
            \g@addto@macro\pagestyle@plainheadings{%
              \expandafter\DeclareDocumentCommand\csname #1\endcsname{s o m}{%
                \csname pagestyle@class@#1\endcsname*{##3}}}%
          \fi}
        \newcommand\pagestyle@matter{\csname if@mainmatter\endcsname\else\@tempswafalse\fi}
        \newcommand\pagestyle@numbered[3]{%
          \@tempswatrue
          \ifnum#2>\c@secnumdepth\@tempswafalse\fi
          \ifnum#2=\z@\ifcsname if@mainmatter\endcsname\pagestyle@matter\fi\fi
          \if@tempswa
            \pagestyle@heading{#2}{\csname the#1\endcsname\hspace{.4em}#3}%
          \else
            \pagestyle@heading{#2}{#3}%
          \fi}
        \AddToHook{begindocument/end}{%
          \nopagecolor
          \csname pagestyle@layout@base\endcsname
          \let\pagestyle@outputpage\@outputpage
          \def\@outputpage{\pagestyle@side\pagestyle@outputpage}%
          \if@filesw\immediate\write\@auxout{\string\providecommand\string\pagestyleheading[3]{}}\fi
          \ifcsname @openrightfalse\endcsname\@openrightfalse\fi
          \ifpagestyle@recto\def\cleardoublepage{\pagestyle@open{text}}\fi
          \count@\pagestyle@level\relax
          \pagestyle@wraplevel\advance\count@\@ne\pagestyle@wraplevel
          \pagestyle@begincolumns}
        \newcommand\pagestyle@wraplevel{%
          \edef\@tempa{\ifcase\count@{chapter}\or{section}\or{subsection}\or{subsubsection}\or{paragraph}%
            \or{subparagraph}\else{}\fi{\the\count@}}%
          \expandafter\pagestyle@wrap\@tempa}

        % The number of the last page, known from the second run on.
        \newcommand\pagestyle@last{?}
        \newcommand\pagestylelastpage[1]{\gdef\pagestyle@last{#1}}
        \AddToHook{enddocument}{\par\pagestyle@endcolumns}
        \AddToHook{enddocument/afterlastpage}{%
          \addtocounter{page}{-1}%
          \edef\@tempa{\thepage}%
          \ifx\@tempa\pagestyle@last\else
            \PackageWarningNoLine{page}{The number of pages changed. Run LaTeX again}%
          \fi
          \if@filesw
            \immediate\write\@auxout{\string\providecommand\string\pagestylelastpage[1]{}}%
            \immediate\write\@auxout{\string\pagestylelastpage{\@tempa}}%
          \fi}

        """#
}
