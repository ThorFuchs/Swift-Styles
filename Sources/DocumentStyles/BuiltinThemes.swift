// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// Shared built-in themes keep their identifiers and values across applications.
public enum BuiltinThemes {
    /// Petrol, Editorial Classic, Sage Modern, Graphite Study, Linen
    /// Editorial and Ocean Notes.
    public static let all: [StyleTheme] = [
        make(
            "00000000-0000-4000-8000-000000000101", "Petrol",
            "A refined theme with measured typography, calm surfaces and a distinctive petrol accent.",
            accent: "#17636A", paper: "#F8F7F2", ink: "#193338", dark: "#1D3438", darkAccent: "#A1D4CD"),
        make(
            "00000000-0000-4000-8000-000000000102", "Editorial Classic",
            "Quiet, elegant book typography with warm white paper.",
            accent: "#75634D", paper: "#FAF8F3", ink: "#30302C", dark: "#292824", darkAccent: "#D7BE9B"),
        make(
            "00000000-0000-4000-8000-000000000103", "Sage Modern",
            "Organic green accents and softly structured editorial layouts.",
            accent: "#507D6D", paper: "#F7F8F2", ink: "#29453D", dark: "#253D36", darkAccent: "#B2D1B9"),
        make(
            "00000000-0000-4000-8000-000000000104", "Graphite Study",
            "High-focus technical reading with restrained neutral contrast.",
            accent: "#455966", paper: "#F3F4F4", ink: "#212A30", dark: "#1B252B", darkAccent: "#BEC9D0"),
        make(
            "00000000-0000-4000-8000-000000000105", "Linen Editorial",
            "Warm, book-like pages with a muted copper highlight.",
            accent: "#89654A", paper: "#FBF6EC", ink: "#49382F", dark: "#352C28", darkAccent: "#D9BBA2"),
        make(
            "00000000-0000-4000-8000-000000000106", "Ocean Notes",
            "Cool blue-green accents for contemporary study notes.",
            accent: "#28778A", paper: "#F1F8F9", ink: "#183840", dark: "#193B48", darkAccent: "#9CD7E0"),
    ]

    /// The built-in theme with an ID.
    /// Theme Studio's themes and the Reader presets.
    public static func theme(_ id: UUID) -> StyleTheme? { (all + readerPresets).first { $0.id == id } }

    private static func make(
        _ uuid: String, _ name: String, _ summary: String, accent: String, paper: String, ink: String, dark: String,
        darkAccent: String
    ) -> StyleTheme {
        let white = "#EFF3EF"
        return StyleTheme(
            formatVersion: 1, id: UUID(uuidString: uuid)!, revision: 1, origin: .builtin, name: name,
            summary: summary, category: "Editorial",
            fonts: [
                ThemeFont(id: "font/body", label: "Body Serif", family: "Georgia", fallback: .serif),
                ThemeFont(id: "font/display", label: "Display Sans", family: "Helvetica Neue", fallback: .sansSerif),
                ThemeFont(id: "font/code", label: "Code Mono", family: "Menlo", fallback: .monospace),
            ],
            colors: [
                ThemeColor(id: "color/paper", label: "Paper", light: paper, dark: dark),
                ThemeColor(id: "color/ink", label: "Ink", light: ink, dark: white),
                ThemeColor(id: "color/accent", label: "Accent", light: accent, dark: darkAccent),
                ThemeColor(id: "color/muted", label: "Muted Ink", light: "#536B6A", dark: "#B8D0CA"),
                ThemeColor(id: "color/rule", label: "Rule", light: "#B1CEC6", dark: "#54756F"),
                ThemeColor(id: "color/code", label: "Code Background", light: "#E7F0EA", dark: "#263D3E"),
                ThemeColor(id: "color/heading", label: "Heading", alias: "color/accent"),
                ThemeColor(id: "color/link", label: "Link", alias: "color/accent"),
            ],
            surfaces: [
                ThemeSurface(
                    id: "surface/paper", label: "Quiet Paper", light: paper, lightSecondary: "#E6EFE8", dark: dark,
                    darkSecondary: "#2E5B59"),
                ThemeSurface(
                    id: "surface/sage", label: "Sage Wash", light: "#E3EDE6", lightSecondary: "#B5D4C6",
                    dark: "#214D4A", darkSecondary: "#467F78"),
                ThemeSurface(
                    id: "surface/code", label: "Code Panel", light: "#E7F0EA", lightSecondary: "#D2E2DA",
                    dark: "#263D3E", darkSecondary: "#395C5A"),
                ThemeSurface(
                    id: "surface/quote", label: "Quiet Quote", light: "#F0F5EB", lightSecondary: "#D7E6DD",
                    dark: "#29484A", darkSecondary: "#3D6961"),
                ThemeSurface(
                    id: "surface/table", label: "Table Header", light: "#DFECE6", lightSecondary: "#BDDBD0",
                    dark: "#2C5050", darkSecondary: "#477B71"),
            ],
            scales: [
                ThemeScale(id: "scale/body", label: "Body Medium", kind: .typeSize, value: 17),
                ThemeScale(id: "scale/heading-1", label: "Heading XL", kind: .typeSize, value: 34),
                ThemeScale(id: "scale/heading-2", label: "Heading Large", kind: .typeSize, value: 25),
                ThemeScale(id: "scale/heading-3", label: "Heading Medium", kind: .typeSize, value: 21),
                ThemeScale(id: "scale/spacing-3", label: "Spacing 3", kind: .spacing, value: 16),
                ThemeScale(id: "scale/leading", label: "Editorial Leading", kind: .leading, value: 1.5),
                ThemeScale(id: "scale/measure", label: "Reading Measure", kind: .measure, value: 720),
            ],
            styles: [
                ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                ThemeRoleStyle(role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body"),
                ThemeRoleStyle(
                    role: .h1, fontRef: "font/display", foregroundRef: "color/heading", sizeRef: "scale/heading-1"),
                ThemeRoleStyle(
                    role: .h2, fontRef: "font/display", foregroundRef: "color/heading", sizeRef: "scale/heading-2"),
                ThemeRoleStyle(
                    role: .h3, fontRef: "font/display", foregroundRef: "color/heading", sizeRef: "scale/heading-3"),
                ThemeRoleStyle(
                    role: .h4, fontRef: "font/display", foregroundRef: "color/ink", sizeRef: "scale/heading-3"),
                ThemeRoleStyle(
                    role: .h5, fontRef: "font/display", foregroundRef: "color/ink", sizeRef: "scale/heading-3"),
                ThemeRoleStyle(role: .h6, fontRef: "font/display", foregroundRef: "color/ink", sizeRef: "scale/body"),
                ThemeRoleStyle(role: .link, foregroundRef: "color/link"),
                ThemeRoleStyle(role: .quote, foregroundRef: "color/ink", surfaceRef: "surface/quote"),
                ThemeRoleStyle(
                    role: .code, fontRef: "font/code", foregroundRef: "color/ink", sizeRef: "scale/body",
                    surfaceRef: "surface/code"),
                ThemeRoleStyle(role: .tableHeader, foregroundRef: "color/ink", surfaceRef: "surface/table"),
            ]
        )
    }
}
