import Foundation

/// What the projectors for word processors share: the look of the page roles
/// with every value filled in, and what such a program can't show.
struct OfficePage {
    var style: PageStyle
    let info: PageDocumentInfo
    let mode: ResolvedThemeMode
    let palette: PagePalette
    let colors: [String: String]

    init(style: PageStyle, theme: ResolvedTheme, info: PageDocumentInfo, mode: ThemeMode) {
        self.style = style
        self.info = info
        self.mode = theme.mode(mode)
        palette = PagePalette(style: style, theme: theme)
        colors = Dictionary(uniqueKeysWithValues: palette.colors(self.mode).map { ($0.0, $0.1.hex) })
    }

    struct Look {
        var font: String
        var size: Double
        var bold: Bool
        var italic: Bool
        var color: String
    }

    /// The look of a role. A page number inherits from the header or footer
    /// it stands in.
    func look(_ role: DocumentStyleRole, in part: String) -> Look {
        let outer = part == "header" ? DocumentStyleRole.pageHeader : part == "footer" ? .pageFooter : role
        let own = mode.style(for: role)
        let base = mode.style(for: outer)
        let font = own.font ?? base.font ?? mode.style(for: .body).font
        let weight = own.text.weight ?? base.text.weight ?? .normal
        let number = role == .pageNumber ? "-number" : ""
        return Look(
            font: font.map(Self.family) ?? "Times New Roman",
            size: (own.size ?? base.size ?? mode.style(for: .body).size)?.points ?? 12,
            bold: [.semibold, .bold, .bolder].contains(weight),
            italic: (own.text.slant ?? base.text.slant) == .italic, color: colors["\(part)\(number)"]!)
    }

    /// Word processors know no generic families, so the interface font
    /// becomes one that they have.
    static func family(_ font: ResolvedFont) -> String {
        guard font.isSystem else { return font.family }
        switch font.generic {
        case .serif: return "Times New Roman"
        case .sansSerif: return "Arial"
        case .monospace: return "Courier New"
        }
    }

    /// The height of the one line of a header or footer, in points.
    func lineHeight(_ role: DocumentStyleRole) -> Double {
        let part = role == .pageHeader ? "header" : "footer"
        return max(look(role, in: part).size, look(.pageNumber, in: part).size) * 1.2
    }

    /// The gaps, made smaller where the line doesn't fit into the margin. The
    /// line would push the text down.
    var headerGap: Double { min(style.headerGap.points, max(style.margins.top.points - lineHeight(.pageHeader), 0)) }
    var footerGap: Double { min(style.footerGap.points, max(style.margins.bottom.points - lineHeight(.pageFooter), 0)) }

    var chapterLevel: Int { info.chapterLevel }
    var textWidth: Double { style.textArea(page: 1).width }
    var columnWidth: Double {
        (textWidth - Double(style.columns.count - 1) * style.columns.gap.points) / Double(style.columns.count)
    }

    func watermarkSize(_ watermark: PageWatermark) -> Double {
        mode.style(for: .pageWatermark).size?.points
            ?? style.pageSize.width.points * 0.7 / CSSPageProjector.estimatedWidth(watermark.text)
    }

    /// Left, middle and right of a header or footer on a page.
    func places(_ running: PageRunningText?, page: Int) -> [[PageContent]]? {
        guard let running, !running.contents.isEmpty else { return nil }
        let band = page.isMultiple(of: 2) ? running.verso ?? running.recto : running.recto
        return style.bindsRight(page: page)
            ? [band.outside, band.center, band.inside] : [band.inside, band.center, band.outside]
    }

    enum Program: String {
        case word = "Word"
        case libreOffice = "LibreOffice"
    }

    func losses(_ target: Program) -> [PageTargetLoss] {
        let program = target.rawValue
        var result: [PageTargetLoss] = []
        let opens = style.chapterStart != .running
        let variants = opens ? [style.opener.header, style.opener.footer] : []
        let contents = Set(
            ([style.header, style.footer] + variants.map { $0.resolved(nil) }).flatMap { $0?.contents ?? [] })
        if style.bleed.value != 0 {
            result.append(.init(part: "bleed", reason: "\(program) has no bleed, so the pages are as large as the paper."))
        }
        if style.chapterStart == .recto, style.blank != .bare || style.watermark != nil || colors["blank"] != "#FFFFFF" {
            result.append(
                .init(
                    part: "blank",
                    reason: "\(program) leaves the page before a recto chapter empty, without color, header, footer and watermark."))
        }
        if style.sides == .double, style.numbering.start.isMultiple(of: 2) {
            result.append(
                .init(
                    part: "numbering.start",
                    reason: "\(program) puts even page numbers on verso, so the first page is a verso page."))
        }
        if style.numbering.start != 1, contents.contains(.pageCount) {
            result.append(
                .init(part: "footer.page-count", reason: "\(program) shows the number of pages, not the number of the last one."))
        }
        if target == .word, contents.contains(.chapterTitle) {
            result.append(
                .init(part: "header.chapter-title", reason: "Before the first chapter, Word shows that chapter's title already."))
        }
        if contents.contains(.sectionTitle) {
            let reason =
                target == .word
                ? "Word shows the last section before the page or, if there is none, the next one, also from another chapter."
                : "Before the first section of a chapter, LibreOffice shows the chapter's title."
            result.append(.init(part: "header.section-title", reason: reason))
        }
        if target == .libreOffice, contents.contains(.sectionTitle) || (!opens && contents.contains(.chapterTitle)) {
            result.append(
                .init(
                    part: "header.title",
                    reason: "LibreOffice shows the title at the top of the page, not one that starts further down."))
        }
        if target == .word, style.sides == .double, style.chapterStart == .newPage, style.opener != PageVariant(),
            [style.opener.header.resolved(style.header), style.opener.footer.resolved(style.footer)]
                .contains(where: { places($0, page: 1) != places($0, page: 2) })
        {
            result.append(
                .init(part: "opener", reason: "Word has one header and footer for first pages, so on verso they stand as on recto."))
        }
        for (part, role, margin, gap, running) in [
            ("headerGap", DocumentStyleRole.pageHeader, style.margins.top, style.headerGap, style.header),
            ("footerGap", .pageFooter, style.margins.bottom, style.footerGap, style.footer),
        ] where running != nil && gap.points + lineHeight(role) > margin.points {
            result.append(.init(part: part, reason: "\(program) can't set a header or footer beyond the paper, so the gap is smaller."))
        }
        for role in [DocumentStyleRole.pageHeader, .pageFooter, .pageNumber, .pageWatermark] {
            switch mode.style(for: role).text.weight {
            case .medium: result.append(.init(part: role.rawValue, reason: "\(program) writes a medium weight as regular."))
            case .semibold: result.append(.init(part: role.rawValue, reason: "\(program) writes a semibold weight as bold."))
            default: break
            }
        }
        return result
    }

    /// Text for XML 1.0. Characters it can't hold become spaces.
    static func xml(_ text: String) -> String {
        CSSPageProjector.xml(text).replacingOccurrences(of: "\u{FFFE}", with: " ")
            .replacingOccurrences(of: "\u{FFFF}", with: " ")
    }
}
