#if canImport(SwiftUI)
import DocumentStyles
import SwiftUI

/// A sample page in a theme: headings, a paragraph with a link, strong and
/// emphasized text, a quote and a code block. It approximates what the
/// Typst and CSS projectors make; the document itself is the reference.
public struct ThemePreview: View {
    private let theme: StyleTheme
    private let mode: ThemeMode
    /// The size of the sample. Below 1 it is a small overview for a narrow column, with narrow margins.
    private let zoom: Double

    public init(theme: StyleTheme, mode: ThemeMode) {
        self.init(theme: theme, mode: mode, zoom: 1)
    }

    init(theme: StyleTheme, mode: ThemeMode, zoom: Double) {
        self.theme = theme
        self.mode = mode
        self.zoom = zoom
    }

    public var body: some View {
        if let resolved = try? ResolvedTheme(theme) {
            page(resolved.mode(mode))
        } else {
            ContentUnavailableView("No Preview", systemImage: "eye.slash")
        }
    }

    private func page(_ theme: ResolvedThemeMode) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                text("A Theme for Documents", theme.style(for: .h1), theme, scale: 2)
                    .padding(.bottom, 10)
                paragraph(theme)
                text("Headings and Text", theme.style(for: .h2), theme, scale: 1.5)
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                text(
                    "Each part of a document takes its font, size and color from the theme.",
                    theme.style(for: .paragraph), theme)
                text("A Smaller Heading", theme.style(for: .h3), theme, scale: 1.25)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                quote(theme)
                    .padding(.vertical, 10)
                code(theme)
            }
            .frame(maxWidth: min(theme.measure.points * 1.25, 560), alignment: .leading)
            .padding(zoom < 1 ? 16 : 28)
            .frame(maxWidth: .infinity)
        }
        .background(color(theme.paper))
        .environment(\.colorScheme, mode == .light ? .light : .dark)
    }

    private func paragraph(_ theme: ResolvedThemeMode) -> some View {
        let body = theme.style(for: .paragraph)
        var result = AttributedString("Typst sets this paragraph in the theme’s body font. A ")
        var link = AttributedString("link")
        link.foregroundColor = color(theme.style(for: .link).foreground ?? theme.accent)
        if theme.style(for: .link).text.decoration != StyleTextDecoration.none {
            link.underlineStyle = .single
        }
        var strong = AttributedString("strong words")
        strong.font = font(theme.style(for: .strong), fallback: body, theme, weight: .bold)
        strong.foregroundColor = theme.style(for: .strong).foreground.map(color)
        var emphasis = AttributedString("emphasis")
        emphasis.font = font(theme.style(for: .emphasis), fallback: body, theme, italic: true)
        emphasis.foregroundColor = theme.style(for: .emphasis).foreground.map(color)
        result += link + AttributedString(", ") + strong + AttributedString(" and ") + emphasis
        result += AttributedString(" stand out from the text around them.")
        return Text(result)
            .font(font(body, fallback: theme.style(for: .body), theme))
            .foregroundStyle(color(body.foreground ?? theme.style(for: .body).foreground ?? theme.ink))
            .lineSpacing(lineSpacing(theme, size: size(body, theme)))
            .padding(.bottom, theme.paragraphSpacing.points)
    }

    private func quote(_ theme: ResolvedThemeMode) -> some View {
        let style = theme.style(for: .quote)
        return HStack(spacing: 12) {
            Rectangle().fill(color(theme.rule)).frame(width: 3)
            text("A quote stands apart from the text.", style, theme)
                .foregroundStyle(color(style.foreground ?? theme.muted))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func code(_ theme: ResolvedThemeMode) -> some View {
        let style = theme.style(for: .code)
        return Text("#let theme = \"\(self.theme.name)\"")
            .font(font(style, fallback: style, theme, monospaced: true))
            .foregroundStyle(color(style.foreground ?? theme.ink))
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                surface(style.surface) ?? AnyShapeStyle(color(theme.code)), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: Styling

    private func text(
        _ string: String, _ style: ResolvedRoleStyle, _ theme: ResolvedThemeMode, scale: Double = 1
    ) -> some View {
        let body = theme.style(for: .body)
        return Text(string)
            .font(font(style, fallback: body, theme, scale: scale))
            .foregroundStyle(color(style.foreground ?? body.foreground ?? theme.ink))
            .lineSpacing(lineSpacing(theme, size: size(style, theme, scale: scale)))
            .frame(maxWidth: .infinity, alignment: alignment(style.layout.alignment))
            .multilineTextAlignment(textAlignment(style.layout.alignment))
    }

    private func size(_ style: ResolvedRoleStyle, _ theme: ResolvedThemeMode, scale: Double = 1) -> Double {
        if let size = style.size { return size.points }
        return (theme.style(for: .body).size?.points ?? 12.75) * scale
    }

    private func lineSpacing(_ theme: ResolvedThemeMode, size: Double) -> Double {
        max(0, (theme.leading - 1.2) * size * zoom)
    }

    private func font(
        _ style: ResolvedRoleStyle, fallback: ResolvedRoleStyle, _ theme: ResolvedThemeMode, scale: Double = 1,
        weight: Font.Weight? = nil, italic: Bool = false, monospaced: Bool = false
    ) -> Font {
        let points = CGFloat(size(style, theme, scale: scale) * zoom) * 4 / 3
        let resolved = style.font ?? fallback.font
        var result: Font
        if let resolved, !monospaced || resolved.generic == .monospace {
            result = Font.custom(resolved.family, fixedSize: points)
        } else {
            result = Font.system(size: points, design: monospaced ? .monospaced : .serif)
        }
        if let weight = style.text.weight.map(Self.weight) ?? weight {
            result = result.weight(weight)
        }
        if style.text.slant == .italic || (italic && style.text.slant == nil) {
            result = result.italic()
        }
        return result
    }

    private static func weight(_ weight: StyleFontWeight) -> Font.Weight {
        switch weight {
        case .normal: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .bolder: .heavy
        }
    }

    private func alignment(_ value: StyleAlignment?) -> Alignment {
        switch value {
        case .center: .center
        case .end: .trailing
        default: .leading
        }
    }

    private func textAlignment(_ value: StyleAlignment?) -> TextAlignment {
        switch value {
        case .center: .center
        case .end: .trailing
        default: .leading
        }
    }

    private func color(_ value: ThemeColorValue) -> Color {
        Color(themeHex: value.hex)
    }

    private func surface(_ value: ResolvedSurface?) -> AnyShapeStyle? {
        switch value {
        case .solid(let fill): AnyShapeStyle(color(fill))
        case .linear(let start, let end, _):
            // A theme gradient runs from left to right, as in CSS and Typst.
            AnyShapeStyle(LinearGradient(colors: [color(start), color(end)], startPoint: .leading, endPoint: .trailing))
        case nil: nil
        }
    }
}
#endif
