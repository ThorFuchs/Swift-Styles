// SPDX-License-Identifier: Apache-2.0
// Padding, borders and corners from DTCG tokens, on the Petrol example.
import DesignTokensCore
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing

private func json(_ text: String) throws -> JSONValue { try JSONValue(data: Data(text.utf8)) }

/// Petrol with a few box tokens and a quote whose style sets them.
private func sources(style: String, tokens: String = "") throws -> StyleProjectSources {
    var sources = try Petrol.sources()
    var resolver = try #require(sources.resolver.objectValue)
    var sets = try #require(resolver["sets"]?.objectValue)
    let box = """
    {"sources": [{
      "box": {
        "pad": {"$type": "dimension", "$value": {"value": 0.75, "unit": "rem"}},
        "none": {"$type": "dimension", "$value": {"value": 0, "unit": "px"}},
        "bar": {"$type": "border", "$value": {"color": "{color.ink}", "width": {"value": 4, "unit": "px"}, "style": "solid"}},
        "off": {"$type": "border", "$value": {"color": "{color.ink}", "width": "{box.none}", "style": "solid"}}
        \(tokens)
      }}]}
    """
    sets["box"] = try json(box)
    resolver["sets"] = .object(sets)
    resolver["resolutionOrder"] = .array(
        (resolver["resolutionOrder"]?.arrayValue ?? []) + [.object(["$ref": .string("#/sets/box")])])
    sources.resolver = .object(resolver)
    for (path, name) in [("box.pad", "pad"), ("box.bar", "bar"), ("box.off", "off"), ("box.see", "see")] {
        try sources.styles.set(["resourceNames", path], to: .string(name))
    }
    try sources.styles.set(["styles", "aside"], to: json(style))
    try sources.styles.set(["assignments", "blockquote"], to: .string("aside"))
    return sources
}

private func resolve(_ tokens: String) throws -> PortableTheme {
    let document = ##"{"sets": {"s": {"sources": [\##(tokens)]}}, "resolutionOrder": [{"$ref": "#/sets/s"}]}"##
    return try DTCGResolver(data: Data(document.utf8)).resolvePortable()
}

@Test func borderTokensResolveTheirParts() throws {
    let red = ##"{"colorSpace": "srgb", "components": [1, 0, 0], "alpha": 1}"##
    let theme = try resolve("""
        {"line": {"$type": "border", "$value": {"color": \(red), "width": "{w}", "style": "dotted"}},
         "same": {"$type": "border", "$value": "{line}"},
         "w": {"$type": "dimension", "$value": {"value": 2, "unit": "px"}}}
        """)
    #expect(theme.border("line")?.width == 2 && theme.border("line")?.style == .dotted)
    #expect(theme.border("line")?.color.red == 1)
    #expect(theme.border("same") == theme.border("line"))

    #expect(throws: DesignTokenError.typeMismatch("w")) {
        try resolve("""
            {"line": {"$type": "border", "$value": {"color": "{w}", "width": "{w}", "style": "solid"}},
             "w": {"$type": "dimension", "$value": {"value": 2, "unit": "px"}}}
            """)
    }
    // A missing part and a dash pattern given as an object are refused, not approximated.
    for value in [
        "{\"color\": \(red), \"style\": \"solid\"}",
        "{\"color\": \(red), \"width\": {\"value\": 1, \"unit\": \"px\"}, \"style\": {\"dashArray\": [], \"lineCap\": \"round\"}}",
    ] {
        #expect(throws: DesignTokenError.self) { try resolve("{\"line\": {\"$type\": \"border\", \"$value\": \(value)}}") }
    }
}

@Test func aStyleSetsTheBoxInBothTargets() throws {
    let compiled = try sources(style: """
        {"paddingBlock": "box.none", "paddingInline": "box.pad", "borderStart": "box.bar", "radius": "box.none"}
        """).compile()
    let css = try compiled.css(mode: .light).source
    #expect(css.contains("padding-block: 0px; padding-inline: 0.75rem; border-inline-start: 0.25rem solid #0B3C44; border-radius: 0px;"))
    #expect(try compiled.css(mode: .dark).source.contains("border-inline-start: 0.25rem solid #F5F9F9;"))
    let typst = try compiled.typst(availableFamilies: ["Source Sans 3"]).theme.source
    #expect(typst.contains("inset: (x: 9pt - 1em, y: 0pt), stroke: (left: 3pt + c.blockquote-border-left), radius: 0pt"))
    let role = try #require(compiled.roles.first { $0.role == "blockquote" })
    #expect(role.properties["borderStart"] == .init(style: "aside", source: "box.bar"))
}

@Test func oneSideWinsOverTheBorderOfEverySide() throws {
    // The parent sets one side, the child all of them: the side keeps its own token.
    var sources = try sources(style: #"{"inherits": "frame", "border": "box.bar"}"#)
    try sources.styles.set(["styles", "frame"], to: json(#"{"borderTop": "box.off"}"#))
    let box = try sources.compile().resolved.light.style(for: .quote).box
    #expect(box.borderTop == .zero)
    #expect(box.borderEnd != nil && box.borderEnd == box.borderStart && box.borderEnd == box.borderBottom)

    // Removing the side's token gives it the border of the others back.
    try sources.styles.set(["styles", "aside", "borderTop"], to: .null)
    let same = try sources.compile().resolved.light.style(for: .quote).box
    #expect(same.borderTop == same.borderEnd)
}

@Test func aBoxOnARoleWithoutOneIsLeftOutWithAWarning() throws {
    var sources = try sources(style: #"{"border": "box.bar", "radius": "box.pad"}"#)
    try sources.styles.set(["assignments", "heading.2"], to: .string("aside"))
    let compiled = try sources.compile()
    let warned = compiled.diagnostics.filter { $0.code == "property-not-allowed" && $0.subject == "heading.2" }
    #expect(warned.count == 2)
    #expect(compiled.resolved.light.style(for: .h2).box.isEmpty)
}

@Test func aDiagramPartTakesOneLineFromTheProject() throws {
    var sources = try sources(style: #"{"borderTop": "box.off", "border": "box.bar", "radius": "box.pad"}"#)
    try sources.styles.set(["assignments", "diagram.node"], to: .string("aside"))
    let compiled = try sources.compile()
    let warned = compiled.diagnostics.filter { $0.code == "property-not-allowed" && $0.subject == "diagram.node" }
    #expect(warned.count == 1)
    let box = compiled.resolved.light.style(for: .diagramNode).box
    #expect(box.line != nil && box.line != .zero && box.borderStart == box.line && box.radius != nil)
    #expect(compiled.theme.formatVersion == 6)
    #expect(RoleStudio.properties(for: .diagramEdge) == [.border])
}

@Test func translucentBordersAreRefused() throws {
    let see = #", "see": {"$type": "border", "$value": {"color": {"colorSpace": "srgb", "components": [0, 0, 0], "alpha": 0.5}, "width": {"value": 1, "unit": "px"}, "style": "solid"}}"#
    let project = try sources(style: #"{"border": "box.see"}"#, tokens: see)
    #expect(throws: StyleCompileError.self) { try project.compile() }
}

@Test func theStudioOffersBorderTokensAndAppliesThem() throws {
    var draft = StyleProjectDraft(sources: try sources(style: "{}"))
    let studio = try draft.roleStudio()
    #expect(studio.candidates(for: .border) == ["box.bar", "box.off"])
    #expect(studio.candidates(for: .radius).contains("box.pad"))
    #expect(RoleStudio.properties(for: .tableBodyCell).contains(.paddingInline))
    #expect(!RoleStudio.properties(for: .tableBodyCell).contains(.border))
    try draft.setRoleProperty(.borderStart, for: .code, to: .value("box.bar"))
    let compiled = try draft.sources.compile()
    #expect(compiled.resolved.light.style(for: .code).box.borderStart != nil)
    #expect(throws: StyleAssignmentError.valueNotFound(property: "border", value: "box.pad")) {
        try draft.setRoleProperty(.border, for: .code, to: .value("box.pad"))
    }
}

@Test func aThemeWithBoxesRoundTripsThroughDTCG() throws {
    let theme = StyleTheme(
        name: "Boxes", fonts: [ThemeFont(id: "font/a", label: "A", family: "AAA", fallback: .serif)],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#000000"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
        ],
        surfaces: [], scales: [ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 4)],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink"),
            ThemeRoleStyle(role: .quote, box: .init(
                paddingBlock: .zero, borderStart: .line(width: "scale/line", color: "color/ink", style: .dotted))),
        ])
    #expect(try StyleThemeDTCG.import(StyleThemeDTCG.export(theme)) == theme)
}
