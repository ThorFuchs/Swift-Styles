// SPDX-License-Identifier: Apache-2.0
// Main's DTCGResolverTests (c8b2f10) against the portable reader: `resolve` → `resolvePortable`.
import ColorKit
import Foundation
import Testing
@testable import DesignTokensCore

private func hex(_ color: RGBColor?) -> String? {
    color.map { c in "#" + [c.red, c.green, c.blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined() }
}

/// Expected values from the Python spike's receipt (X07B).
@Test(arguments: [
    ("editorial", "#F7F2E8", "#2D302D", "#3C685A", "#C9C4B7", [String]()),
    ("midnight", "#222D36", "#F0F2EF", "#ACD2BD", "#54646C", ["#ACD2BD", "#B5D2F0", "#E9C382"]),
])
func candidateThemesMatchTheSpike(_ name: String, background: String, label: String, fill: String, stroke: String, palette: [String]) throws {
    let resolver = try DTCGResolver.candidate()
    #expect(resolver.modifiers["theme"] == ["editorial", "midnight"])
    let bindings = try StyleBindings.candidate()
    let theme = try resolver.resolvePortable(context: ["theme": name])
    #expect(theme.name == "theme=\(name)")
    func color(_ role: String) -> String? { hex(bindings.roleBindings[role].flatMap(theme.color)) }
    #expect(color("background") == background)
    #expect(color("labelColor") == label)
    #expect(color("areaFill") == fill)
    #expect(color("stroke") == stroke)
    #expect(bindings.value(of: "strokeWidth", in: theme) == .dimension(2))
    #expect(bindings.roleBindings["label"].flatMap(theme.typography)
        == TypographyStyle(fontFamily: "Liberation Sans", fontSize: 16, fontWeight: 400, letterSpacing: 0, lineHeight: 1.25))
    if !palette.isEmpty {
        #expect(bindings.categoricalPalette(in: theme).map { hex($0)! } == palette)
    }
    for role in bindings.typographyRoles {
        #expect(theme.typography(role) != nil, "\(name): \(role)")
    }
}

@Test func defaultContextIsTheDeclaredDefault() throws {
    let theme = try DTCGResolver.candidate().resolvePortable()
    #expect(hex(theme.color("component.canvas.fill")) == "#F7F2E8")
    #expect(theme.name == "theme=editorial")
}

private func resolve(_ tokens: String) throws -> PortableTheme {
    let json = ##"{"sets": {"s": {"sources": [\##(tokens)]}}, "resolutionOrder": [{"$ref": "#/sets/s"}]}"##
    return try DTCGResolver(data: Data(json.utf8)).resolvePortable()
}

@Test func rejectsInvalidDocuments() throws {
    #expect(throws: DesignTokenError.missingAlias("b")) {
        try resolve(#"{"a": {"$type": "color", "$value": "{b}"}}"#)
    }
    #expect(throws: DesignTokenError.aliasCycle("a")) {
        try resolve(#"{"a": {"$type": "color", "$value": "{b}"}, "b": {"$type": "color", "$value": "{a}"}}"#)
    }
    #expect(throws: DesignTokenError.typeMismatch("b")) {
        try resolve(#"{"a": {"$type": "color", "$value": "{b}"}, "b": {"$type": "number", "$value": 2}}"#)
    }
    #expect(throws: DesignTokenError.self) { try resolve(#"{"a": {"$type": "dimension", "$value": {"value": 2, "unit": "rem"}}}"#) }
    #expect(throws: DesignTokenError.self) {
        try resolve(#"{"a": {"$type": "color", "$value": {"colorSpace": "srgb", "components": [2, 0, 0], "alpha": 1}}}"#)
    }
    #expect(throws: DesignTokenError.self) { try resolve(#"{"a": {"$type": "gradient", "$value": []}}"#) }
    #expect(throws: DesignTokenError.self) { try resolve(#"{"a": {"$type": "strokeStyle", "$value": "wavy"}}"#) }
    #expect(try resolve(#"{"a": {"$type": "strokeStyle", "$value": "dashed"}}"#)["a"] == .strokeStyle(.dashed))

    let resolver = try DTCGResolver.candidate()
    #expect(throws: DesignTokenError.unknownContext("theme=unknown")) { try resolver.resolvePortable(context: ["theme": "unknown"]) }
    #expect(throws: DesignTokenError.unknownContext("locale")) { try resolver.resolvePortable(context: ["locale": "de"]) }
}

@Test func rejectsTypeChangingOverride() throws {
    let json = ##"""
    {"sets": {"a": {"sources": [{"x": {"$type": "number", "$value": 1}}]},
              "b": {"sources": [{"x": {"$type": "fontWeight", "$value": 400}}]}},
     "resolutionOrder": [{"$ref": "#/sets/a"}, {"$ref": "#/sets/b"}]}
    """##
    #expect(throws: DesignTokenError.typeChangingOverride("x")) {
        try DTCGResolver(data: Data(json.utf8)).resolvePortable()
    }
}

// Probe additions: the portable path reads family names without any font provider.
@Test func typographyCandidateReadsFamilyNamesWithoutAProvider() throws {
    let theme = try DTCGResolver.typographyCandidate().resolvePortable()
    #expect(theme.fontFamily("font.body") == "Source Sans 3")
    #expect(theme.fontFamily("font.code") == "Cascadia Mono")
    #expect(theme.fontFamily("primitive.font.familySans") == "Source Sans 3")
    #expect(theme.typography("component.axisLabel.typography") == theme.typography("font.body"))
    #expect(theme.typography("font.code")
        == TypographyStyle(fontFamily: "Cascadia Mono", fontSize: 14, fontWeight: 400, letterSpacing: 0, lineHeight: 1.4))
}

@Test func remNeedsAnExplicitBaseAndBecomesPx() throws {
    let json = ##"{"sets": {"s": {"sources": [{"measure": {"$type": "dimension", "$value": {"value": 36, "unit": "rem"}}}]}}, "resolutionOrder": [{"$ref": "#/sets/s"}]}"##
    let resolver = try DTCGResolver(data: Data(json.utf8))
    #expect(throws: DesignTokenError.invalidValue("measure", "rem needs a px-per-rem base")) { try resolver.resolvePortable() }
    #expect(try resolver.resolvePortable(pxPerRem: 16).dimension("measure") == 576)
    #expect(try resolver.resolvePortable(pxPerRem: 17).dimension("measure") == 612)
    #expect(throws: DesignTokenError.self) { try resolver.resolvePortable(pxPerRem: 0) }
    #expect(throws: DesignTokenError.self) {
        try resolve(#"{"a": {"$type": "dimension", "$value": {"value": 2, "unit": "em"}}}"#)
    }
}

@Test func groupTypeIsInheritedAndATokenTypeWins() throws {
    let theme = try resolve(##"""
    {"space": {"$type": "dimension", "$description": "Spacing",
               "s": {"$value": {"value": 8, "unit": "px"}},
               "inner": {"m": {"$value": {"value": 12, "unit": "px"}}},
               "ratio": {"$type": "number", "$value": 1.5}}}
    """##)
    #expect(theme.dimension("space.s") == 8 && theme.dimension("space.inner.m") == 12)
    #expect(theme.number("space.ratio") == 1.5)
    // Without any type the token is refused, never guessed.
    #expect(throws: DesignTokenError.self) { try resolve(#"{"a": {"$value": 2}}"#) }
    #expect(throws: DesignTokenError.self) { try resolve(#"{"g": {"$extends": "{x}", "a": {"$type": "number", "$value": 2}}}"#) }
}
