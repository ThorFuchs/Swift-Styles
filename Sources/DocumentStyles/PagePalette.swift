import Foundation

/// The colors the pages of a page style take from a theme, the same for every
/// target.
struct PagePalette {
    let style: PageStyle
    let theme: ResolvedTheme

    /// The colors of a mode by name.
    func colors(_ mode: ResolvedThemeMode) -> [(String, ThemeColorValue)] {
        let header = mode.style(for: .pageHeader).foreground ?? mode.muted
        let footer = mode.style(for: .pageFooter).foreground ?? mode.muted
        let number = mode.style(for: .pageNumber).foreground
        return [
            ("base", style.background.value(in: mode)),
            ("opener", (style.opener.background ?? style.background).value(in: mode)),
            ("blank", (style.blank.background ?? style.background).value(in: mode)),
            ("cover", style.cover.background.value(in: mode)),
            ("cover-text", style.cover.foreground.value(in: mode)), ("header", header), ("footer", footer),
            ("header-number", number ?? header), ("footer-number", number ?? footer),
            ("watermark", mode.style(for: .pageWatermark).foreground ?? mode.accent),
        ]
    }

    /// Header, footer and page number against the backgrounds they stand
    /// on, and the text of the cover.
    func diagnostics() -> [ThemeDiagnostic] {
        var result: [ThemeDiagnostic] = []
        for mode in ThemeMode.allCases {
            let colors = Dictionary(uniqueKeysWithValues: colors(theme.mode(mode)))
            func low(_ foreground: String, on background: String) -> Bool {
                (ThemeHex.contrast(colors[foreground]!.hex, colors[background]!.hex) ?? 0) < 4.5
            }
            var kinds: [(String, PageRunningText?, PageRunningText?)] = [
                ("base", style.header, style.footer),
                ("blank", style.blank.header.resolved(style.header), style.blank.footer.resolved(style.footer)),
            ]
            if style.chapterStart != .running {
                kinds.append(
                    ("opener", style.opener.header.resolved(style.header), style.opener.footer.resolved(style.footer)))
            }
            var roles: [DocumentStyleRole] = []
            for (kind, header, footer) in kinds {
                for (name, role, text) in [
                    ("header", DocumentStyleRole.pageHeader, header), ("footer", .pageFooter, footer),
                ] {
                    let contents = text?.contents ?? []
                    let isNumber = { (content: PageContent) in content == .pageNumber || content == .pageCount }
                    if contents.contains(where: { !isNumber($0) }), low(name, on: kind) { roles.append(role) }
                    if contents.contains(where: isNumber), low("\(name)-number", on: kind) { roles.append(.pageNumber) }
                }
            }
            for role in DocumentStyleRole.allCases where roles.contains(role) {
                result.append(
                    .init(
                        .lowContrast, role: role, mode: mode,
                        detail: "\(role.title) has a contrast below 4.5:1 in \(mode.rawValue)."))
            }
            if low("cover-text", on: "cover") {
                result.append(
                    .init(
                        .lowContrast, role: .paper, mode: mode,
                        detail: "The text of the cover has a contrast below 4.5:1 in \(mode.rawValue)."))
            }
        }
        return result
    }
}
