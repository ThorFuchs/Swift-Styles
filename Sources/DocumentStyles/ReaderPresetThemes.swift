// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// Reader presets retain the appearance of existing documents.
extension BuiltinThemes {
    /// System, Editorial, Technical and Compact, in the order the Reader lists them.
    public static let readerPresets: [StyleTheme] = [
        preset(
            "00000000-0000-4000-8000-000000000201", "System",
            "Clean system typography on white paper.", sans: true,
            headingScale: 0.96, spacingScale: 1, leading: 1.7,
            light: .init(
                paper: "#FFFFFF", ink: "#222428", muted: "#575B65", rule: "#DDE0E5",
                code: "#F3F4F6", accent: "#235FBA", quote: "#F6F8FC"),
            dark: .init(
                paper: "#202124", ink: "#F1F2F4", muted: "#C0C3CC", rule: "#494C53",
                code: "#303238", accent: "#9CC6FF", quote: "#2B3039")),
        preset(
            "00000000-0000-4000-8000-000000000202", "Editorial",
            "Serif reading typography on warm paper.", sans: false,
            headingScale: 1, spacingScale: 1, leading: 1.7,
            light: .init(
                paper: "#FAF7F0", ink: "#27241F", muted: "#655D52", rule: "#DED6C9",
                code: "#EEE9DF", accent: "#62488D", quote: "#F1EBE0"),
            dark: .init(
                paper: "#262524", ink: "#F1EAE1", muted: "#C5BBAF", rule: "#514D48",
                code: "#353330", accent: "#D4BCFA", quote: "#302E2B")),
        preset(
            "00000000-0000-4000-8000-000000000203", "Technical",
            "Cool, slightly denser sans typography for technical documents.", sans: true,
            headingScale: 0.94, spacingScale: 0.96, leading: 1.7,
            light: .init(
                paper: "#F5F8FB", ink: "#172B40", muted: "#4C6378", rule: "#CEDBE7",
                code: "#E7EEF6", accent: "#12628D", quote: "#ECF4FA"),
            dark: .init(
                paper: "#172331", ink: "#EDF5FC", muted: "#B2C6D7", rule: "#3D5063",
                code: "#25384B", accent: "#86D8F0", quote: "#1E3041")),
        preset(
            "00000000-0000-4000-8000-000000000204", "Compact",
            "Dense sans typography with tight spacing.", sans: true,
            headingScale: 0.88, spacingScale: 0.68, leading: 1.598,
            light: .init(
                paper: "#FCFCFA", ink: "#272B27", muted: "#5B615A", rule: "#D9DDD6",
                code: "#F0F2ED", accent: "#365B42", quote: "#F0F3EC"),
            dark: .init(
                paper: "#232723", ink: "#F0F3ED", muted: "#BDC7B9", rule: "#4B544A",
                code: "#333A32", accent: "#B0DBBB", quote: "#2C342C")),
    ]

    struct PresetPalette {
        let paper: String, ink: String, muted: String, rule: String, code: String, accent: String, quote: String
    }

    private static func preset(
        _ uuid: String, _ name: String, _ summary: String, sans: Bool, headingScale: Double,
        spacingScale: Double, leading: Double, light: PresetPalette, dark: PresetPalette
    ) -> StyleTheme {
        func rem(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }
        let bodyFamily =
            sans
            ? ThemeFont(id: "font/body", label: "Body", family: ResolvedFont.systemFamily, fallback: .sansSerif)
            : ThemeFont(id: "font/body", label: "Body", family: "Georgia", fallback: .serif)
        func color(_ id: String, _ label: String, _ key: KeyPath<PresetPalette, String>) -> ThemeColor {
            ThemeColor(id: id, label: label, light: light[keyPath: key], dark: dark[keyPath: key])
        }
        return StyleTheme(
            id: UUID(uuidString: uuid)!, revision: 1, origin: .builtin, name: name, summary: summary,
            category: "Reader",
            fonts: [
                bodyFamily,
                ThemeFont(id: "font/code", label: "Code", family: "Menlo", fallback: .monospace),
            ],
            colors: [
                color("color/paper", "Paper", \.paper),
                color("color/ink", "Ink", \.ink),
                color("color/muted", "Muted Ink", \.muted),
                color("color/rule", "Rule", \.rule),
                color("color/code", "Code Background", \.code),
                color("color/accent", "Accent", \.accent),
                color("color/quote", "Quote Background", \.quote),
            ],
            surfaces: [
                ThemeSurface(id: "surface/code", label: "Code Panel", light: light.code, dark: dark.code),
                ThemeSurface(id: "surface/quote", label: "Quote", light: light.quote, dark: dark.quote),
            ],
            scales: [
                ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 1, unit: .rem),
                ThemeScale(
                    id: "scale/heading-1", label: "Heading 1", kind: .typeSize,
                    value: rem(2.25 * headingScale), unit: .rem),
                ThemeScale(
                    id: "scale/heading-2", label: "Heading 2", kind: .typeSize,
                    value: rem(1.45 * headingScale), unit: .rem),
                ThemeScale(
                    id: "scale/heading-3", label: "Heading 3", kind: .typeSize,
                    value: rem(1.22 * headingScale), unit: .rem),
                ThemeScale(
                    id: "scale/spacing-3", label: "Paragraph Spacing", kind: .spacing,
                    value: rem(1.2 * spacingScale), unit: .rem),
                ThemeScale(
                    id: "scale/heading-before", label: "Heading Space Above", kind: .spacing,
                    value: rem(2 * spacingScale), unit: .rem),
                ThemeScale(id: "scale/leading", label: "Leading", kind: .leading, value: leading),
                // The Reader measured 68ch; 36rem is the same line for its body fonts.
                ThemeScale(id: "scale/measure", label: "Reading Measure", kind: .measure, value: 36, unit: .rem),
            ],
            styles: [
                ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                ThemeRoleStyle(
                    role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body",
                    layout: SemanticLayoutBindings(leadingRef: "scale/leading", measureRef: "scale/measure")),
                ThemeRoleStyle(role: .h1, foregroundRef: "color/ink", sizeRef: "scale/heading-1"),
                ThemeRoleStyle(
                    role: .h2, foregroundRef: "color/ink", sizeRef: "scale/heading-2",
                    layout: SemanticLayoutBindings(before: .token("scale/heading-before"))),
                ThemeRoleStyle(role: .h3, foregroundRef: "color/ink", sizeRef: "scale/heading-3"),
                ThemeRoleStyle(role: .link, foregroundRef: "color/accent"),
                ThemeRoleStyle(role: .quote, surfaceRef: "surface/quote"),
                ThemeRoleStyle(role: .code, fontRef: "font/code", surfaceRef: "surface/code"),
                ThemeRoleStyle(role: .tableHeader, foregroundRef: "color/muted"),
            ]
        )
    }
}
