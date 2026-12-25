// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// Sets every property a role permits, one at a time, and compares what the projectors write with what
/// ``ThemeTarget/support(for:of:)`` says. A projector that gains or loses a rule fails here until the table follows.
@Suite struct ThemeTargetSupportTests {
    static let id = UUID()

    static func theme(
        _ role: DocumentStyleRole? = nil, _ property: DocumentStyleProperty? = nil, office: Bool = false
    ) throws -> ResolvedTheme {
        var paper = ThemeRoleStyle(role: .paper, foregroundRef: "color/paper")
        var body = ThemeRoleStyle(
            role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body")
        var other: ThemeRoleStyle?
        if let role, let property {
            switch role {
            case .paper: set(property, on: &paper)
            case .body: set(property, on: &body, office: office)
            default:
                var style = ThemeRoleStyle(role: role)
                set(property, on: &style, office: office)
                other = style
            }
        }
        return try ResolvedTheme(StyleTheme(
            id: id, name: "Probe",
            fonts: [
                ThemeFont(id: "font/a", label: "A", family: "AAA", fallback: .serif),
                ThemeFont(id: "font/z", label: "Z", family: "ZZZ", fallback: .serif),
            ],
            colors: [
                ThemeColor(id: "color/paper", label: "Paper", light: paper.role == role ? "#FFFFF0" : "#FFFFFF", dark: "#000000"),
                ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
                ThemeColor(id: "color/z", label: "Z", light: "#AB12CD", dark: "#CD12AB"),
            ],
            surfaces: [ThemeSurface(id: "surface/z", label: "Z", light: "#FEDCBA", dark: "#ABCDEF")],
            scales: [
                ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
                ThemeScale(id: "scale/z", label: "Z", kind: .typeSize, value: 33),
                ThemeScale(id: "scale/s", label: "Space", kind: .spacing, value: 37),
                ThemeScale(id: "scale/l", label: "Leading", kind: .leading, value: 2.3),
                ThemeScale(id: "scale/m", label: "Measure", kind: .measure, value: 777),
            ],
            palettes: [
                ThemePalette(id: "palette/z", label: "Z", light: ["#123123", "#321321"], dark: ["#123123", "#321321"])
            ],
            styles: [paper, body] + (other.map { [$0] } ?? [])))
    }

    /// Sets a value that differs from the default of the role. `office` avoids two values that word processors
    /// show as something else: a medium weight, and a line on one side of a word.
    static func set(_ property: DocumentStyleProperty, on style: inout ThemeRoleStyle, office: Bool = false) {
        let role = style.role
        var text = SemanticTextOverrides()
        var layout = SemanticLayoutBindings()
        let space = StyleSpacingBinding.token("scale/s")
        switch property {
        case .font: style.fontRef = "font/z"
        // The paper must be color/paper; its value changes instead.
        case .foreground: style.foregroundRef = role == .paper ? "color/paper" : "color/z"
        case .size: style.sizeRef = "scale/z"
        case .surface: style.surfaceRef = "surface/z"
        case .weight:
            text.weight = role.isCodeToken ? .bold : !office ? .medium : [.strong, .tableHeader, .documentTitle, .contentsTitle, .contentsChapter].contains(role) || role.isHeading ? .normal : .bold
        case .slant: text.slant = role == .emphasis ? .normal : .italic
        case .decoration: text.decoration = role == .link || role == .strikethrough ? StyleTextDecoration.none : .underline
        case .leading: layout.leadingRef = "scale/l"
        case .measure: layout.measureRef = "scale/m"
        case .alignment: layout.alignment = .end
        case .firstLineIndent: layout.firstLineIndent = space
        case .before: layout.before = space
        case .after: layout.after = space
        case .indent: layout.indent = space
        case .itemSpacing: layout.itemSpacing = space
        case .markerPosition: layout.markerPosition = .inside
        case .markerKind: style.marker = role == .orderedMarker ? .upperRoman : .square
        case .palette: style.paletteRef = "palette/z"
        case .padding: style.box = SemanticBoxBindings(paddingInline: space)
        case .border:
            let line = StyleBorderBinding.line(width: "scale/s", color: "color/z", style: .dashed)
            style.box = role.isDiagramPart || office && role == .inlineCode ? SemanticBoxBindings(border: line) : SemanticBoxBindings(borderBottom: line)
        case .radius: style.box = SemanticBoxBindings(radius: space)
        }
        if !text.properties.isEmpty { style.text = text }
        if !layout.properties.isEmpty { style.layout = layout }
    }

    /// The function of the module, and the color entries it reads. The color table alone changes nothing.
    static func effectiveTypst(_ theme: ResolvedTheme) throws -> String {
        let source = TypstThemeProjector.module(for: theme).source
        let start = try #require(source.range(of: "#let theme(")).lowerBound
        let function = String(source[start...])
        let entries = source[..<start].split(separator: "\n").filter { line in
            guard let key = line.split(separator: ":").first?.trimmingCharacters(in: .whitespaces),
                key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" })
            else { return false }
            return function.range(of: "c\\.\(key)(?![A-Za-z0-9-])", options: .regularExpression) != nil
        }
        return function + entries.joined(separator: "\n")
    }

    /// Whether the document differs. A new diagnostic alone changes nothing in it.
    static func differs(_ a: DOCXThemeParts, _ b: DOCXThemeParts) -> Bool {
        [a.styles, a.background, a.settings, a.mathAlignment] != [b.styles, b.background, b.settings, b.mathAlignment]
            || [a.unorderedList, a.orderedList] != [b.unorderedList, b.orderedList]
            || [a.directProperties, a.mathProperties] != [b.directProperties, b.mathProperties] || a.layout != b.layout
    }

    static func differs(_ a: ODTThemeParts, _ b: ODTThemeParts) -> Bool {
        [a.styles, a.tableStyles, a.pageProperties] != [b.styles, b.tableStyles, b.pageProperties]
            || a.mathProperties != b.mathProperties || a.layout != b.layout
    }

    @Test func theTableMatchesWhatTheProjectorsWrite() throws {
        let plain = try Self.theme()
        let plainCSS = CSSThemeProjector.stylesheet(for: plain, mode: .light)
        let plainTypst = try Self.effectiveTypst(plain)
        // The package defines only the colors that a rule uses.
        let plainLaTeX = LaTeXThemeProjector.package(for: plain).source
        let plainWord = DOCXThemeProjector.parts(for: plain)
        let plainText = ODTThemeProjector.parts(for: plain)
        var applied: [ThemeTarget: Int] = [:]
        var total = 0
        for role in DocumentStyleRole.allCases {
            for property in DocumentStyleProperty.allCases where role.properties.contains(property) {
                total += 1
                let theme = try Self.theme(role, property)
                let office = try Self.theme(role, property, office: true)
                for (target, differs) in [
                    (ThemeTarget.css, CSSThemeProjector.stylesheet(for: theme, mode: .light) != plainCSS),
                    (.typst, try Self.effectiveTypst(theme) != plainTypst),
                    (.latex, LaTeXThemeProjector.package(for: theme).source != plainLaTeX),
                    (.docx, Self.differs(DOCXThemeProjector.parts(for: office), plainWord)),
                    (.odt, Self.differs(ODTThemeProjector.parts(for: office), plainText)),
                ] {
                    let support = try #require(target.support(for: property, of: role))
                    #expect(
                        (support == .applied) == differs,
                        "\(target.rawValue) \(role.rawValue).\(property.rawValue): \(support), output differs: \(differs)")
                    if support == .applied { applied[target, default: 0] += 1 }
                    let reported = theme.losses(in: target).contains { $0.role == role && $0.property == property }
                    if case .unsupported = support { #expect(reported) } else { #expect(!reported) }
                }
            }
        }
        #expect(total == 426)
        #expect(applied == [.css: 353, .typst: 321, .latex: 332, .docx: 336, .odt: 336])
    }

    @Test func thePageProjectorsWriteThePageRoles() throws {
        var style = BuiltinPageStyles.book
        style.header = PageRunningText(PageBand(center: [.documentTitle]))
        style.footer = PageRunningText(PageBand(center: [.date, .pageNumber]))
        style.watermark = PageWatermark(text: "Draft")
        var labels = style
        labels.footer = PageRunningText(PageBand(center: [.pageNumber]))
        let options = CSSPageOptions(info: .init(title: "Title", date: "Today"))
        func sources(_ theme: ResolvedTheme) throws -> [String] {
            // Word processors have no medium weight. The projectors say so.
            let word = try DOCXPageProjector.parts(for: style, theme: theme, info: options.info)
            let text = try ODTPageProjector.parts(for: style, theme: theme, info: options.info)
            // CSS has one look for each place, so the number stands alone there.
            return [
                try TypstPageProjector.module(for: style, theme: theme).source,
                try LaTeXPageProjector.package(for: style, theme: theme).source,
                try CSSPageProjector.stylesheet(for: style, theme: theme, options: options).source
                    + CSSPageProjector.stylesheet(for: labels, theme: theme, options: options).source,
                word.files.map(\.xml).joined() + word.losses.map(\.part).joined(),
                text.automaticStyles + text.pictures.map { String(decoding: $0.data, as: UTF8.self) }.joined()
                    + text.losses.map(\.part).joined(),
            ]
        }
        let plain = try sources(Self.theme())
        for role in DocumentStyleRole.allCases where role.isPageFurniture {
            for property in DocumentStyleProperty.allCases where role.properties.contains(property) {
                for target in [ThemeTarget.typst, .css, .latex, .docx, .odt] {
                    guard case .external? = target.support(for: property, of: role) else {
                        Issue.record("\(target.rawValue) \(role.rawValue).\(property.rawValue) isn't external")
                        continue
                    }
                }
                for (before, after) in zip(plain, try sources(Self.theme(role, property))) {
                    #expect(before != after, "\(role.rawValue).\(property.rawValue)")
                }
            }
        }
    }

    @Test func defaultsAreNotLosses() throws {
        // The resolver fills in alert colors and figure widths; the theme sets none of them.
        #expect(try Self.theme().losses(in: .typst).isEmpty)
        #expect(try Self.theme().losses(in: .css).isEmpty)
        #expect(try Self.theme().losses(in: .latex).isEmpty)
        #expect(try Self.theme().losses(in: .docx).isEmpty)
        #expect(try Self.theme().losses(in: .odt).isEmpty)
    }

    @Test func unknownTargetsAndForeignPropertiesHaveNoAnswer() {
        #expect(ThemeTarget(rawValue: "other").support(for: .font, of: .body) == nil)
        #expect(ThemeTarget.css.support(for: .palette, of: .body) == nil)
    }

    @Test func rolesPermitASurfaceExactlyWhenTheyListIt() {
        for role in DocumentStyleRole.allCases {
            #expect(role.permitsSurface == role.properties.contains(.surface), "\(role.rawValue)")
        }
    }

    @Test func alertSurfaceReachesCSSAndIsCheckedForContrast() throws {
        let theme = try Self.theme(.alertWarning, .surface)
        #expect(CSSThemeProjector.stylesheet(for: theme, mode: .light).contains("background: #FEDCBA;"))
        // Light text on the light dark-mode surface: the text of the alert is unreadable there.
        #expect(theme.diagnostics.contains { $0.issue == .lowContrast && $0.role == .alertWarning && $0.mode == .dark })
    }
}
