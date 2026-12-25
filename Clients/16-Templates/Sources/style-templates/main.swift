// SPDX-License-Identifier: Apache-2.0
// Exports a style in every format, one folder per format and case. The templates for word processors
// are also written as template.dotx and template.ott, which Scripts/check-templates.sh opens.
import DocumentStyles
import DocumentStyleTokens
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("usage: style-templates <out-dir>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

// Scripts/check-templates.py looks for these fonts, colors and page styles.
let theme = StyleTheme(
    name: "Check",
    fonts: [
        ThemeFont(id: "font/text", label: "Text", family: "DejaVu Sans", fallback: .sansSerif),
        ThemeFont(id: "font/heading", label: "Heading", family: "Liberation Serif", fallback: .serif),
        ThemeFont(id: "font/code", label: "Code", family: "Liberation Mono", fallback: .monospace),
    ],
    colors: [
        ThemeColor(id: "color/paper", label: "Paper", light: "#FBFAF7", dark: "#101818"),
        ThemeColor(id: "color/ink", label: "Ink", light: "#22302F", dark: "#E6ECEB"),
        ThemeColor(id: "color/accent", label: "Accent", light: "#0B5C63", dark: "#6CC5CC"),
    ],
    surfaces: [ThemeSurface(id: "surface/quote", label: "Quote", light: "#D5E8E6", dark: "#18403F")],
    scales: [ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16)],
    styles: [
        ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
        ThemeRoleStyle(role: .body, fontRef: "font/text", foregroundRef: "color/ink", sizeRef: "scale/body"),
        ThemeRoleStyle(role: .h1, fontRef: "font/heading", foregroundRef: "color/accent", text: .init(weight: .bold)),
        ThemeRoleStyle(role: .documentTitle, foregroundRef: "color/accent"),
        ThemeRoleStyle(role: .strong, foregroundRef: "color/accent"),
        ThemeRoleStyle(role: .quote, surfaceRef: "surface/quote"),
        ThemeRoleStyle(role: .code, fontRef: "font/code"),
    ])
let style = try StyleDocument(theme: theme)

var book = BuiltinPageStyles.book
book.numbering.start = 5
for (name, options) in [
    ("light", StyleExportOptions(pageStyle: BuiltinPageStyles.a4Report, info: .init(title: "Sample"))),
    ("dark", StyleExportOptions(mode: .dark, pageStyle: BuiltinPageStyles.a4Report)),
    ("book", StyleExportOptions(pageStyle: book, info: .init(title: "Sample"))),
    ("plain", StyleExportOptions()),
] {
    for format in StyleExportFormat.allCases {
        let export = try StyleExporter.export(style, as: format, options: options)
        let folder = out.appendingPathComponent(name).appendingPathComponent(format.rawValue)
        for file in export.files {
            let url = folder.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: url)
        }
        if format.isArchive, let data = try export.fileData() {
            try data.write(to: out.appendingPathComponent(name).appendingPathComponent("template.\(format.fileExtension)"))
        }
        try Data(export.findings.map { $0.description + "\n" }.joined().utf8).write(to: out.appendingPathComponent(name).appendingPathComponent("\(format.rawValue).findings.txt"))
    }
}
