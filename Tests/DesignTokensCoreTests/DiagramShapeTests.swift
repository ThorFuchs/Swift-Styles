// SPDX-License-Identifier: Apache-2.0
// The rounded profile and the shape roles, without a font provider.
import ColorKit
import DesignTokensCore
import Foundation
import Testing

private let contexts: [[String: String]] = [[:], ["theme": "editorial"], ["theme": "midnight"]]
private func hex(_ c: RGBColor) -> String {
    [c.red, c.green, c.blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
}

@Test func theOlderProfileStaysPlain() throws {
    for context in contexts {
        let theme = try DiagramProfile.v1.resolver().resolveStrict(context: context)
        #expect(try DiagramProfile.v1.styleBindings().shape(in: theme) == .plain)
    }
    #expect(DiagramShape.plain.gradientStart(for: RGBColor(red: 0, green: 0, blue: 0)) == nil)
}

/// The published values. Another value needs a new case of `DiagramProfile`.
@Test func theRoundedProfileKeepsItsValues() throws {
    let profile = DiagramProfile.rounded, bindings = try profile.styleBindings()
    #expect(try JSONDecoder().decode([DiagramProfile].self, from: Data(#"["diagram-rounded-v1"]"#.utf8)) == [.rounded])
    for context in contexts {
        let theme = try profile.resolver().resolveStrict(context: context), shape = try bindings.shape(in: theme)
        let dark = context["theme"] == "midnight"
        #expect(shape.markRadius == 8 && shape.markGap == 2.5 && shape.markGradient == 0.24)
        #expect(shape.node?.radius == 14 && shape.node?.borderWidth == 0)
        #expect(shape.node.map { hex($0.fill) } == (dark ? "16344D" : "E0F1FF"))
        #expect(bindings.categoricalPalette(in: theme).map(hex) == (dark
            ? ["0091FF", "30D158", "FF9230", "DB34F2", "FF4245", "00D2E0", "FFD600", "B78A66"]
            : ["0088FF", "34C759", "FF8D28", "CB30E0", "FF383C", "00C3D0", "FFCC00", "AC7F5E"]))
        #expect(theme.color("component.canvas.fill").map(hex) == (dark ? "1C1C1E" : "FFFFFF"))
        for role in bindings.typographyRoles {
            #expect(theme.typography(role) == TypographyStyle(fontFamily: "Inter", fontSize: 16, fontWeight: 400, letterSpacing: 0, lineHeight: 1.25))
        }
    }
}

/// A renderer can switch the profile without knowing another role, context or token.
@Test func theRoundedProfileHasEveryRoleAndTokenOfTheOlderOne() throws {
    let old = try DiagramProfile.v1.styleBindings(), new = try DiagramProfile.rounded.styleBindings()
    #expect(new.typographyRoles == old.typographyRoles && new.palette.overflow == old.palette.overflow && new.dataProtection == old.dataProtection)
    #expect(Array(new.palette.categorical.prefix(3)) == old.palette.categorical)  // More categories follow, none moves.
    #expect(old.roleBindings.allSatisfy { new.roleBindings[$0.key] == $0.value })
    for context in contexts {
        let before = try DiagramProfile.v1.resolver().resolveStrict(context: context), after = try DiagramProfile.rounded.resolver().resolveStrict(context: context)
        #expect(Set(before.values.keys).isSubset(of: after.values.keys))
        let scales = try ChartScaleProfile.v1.binding().scales(for: .rounded, context: context)
        #expect(scales.categories == Array(new.categoricalPalette(in: after).prefix(3)) && scales.diagramProfile == .rounded)
    }
}

/// Measured contrast. Green and orange on white stay below the 3:1 that `diagram-v1` keeps: they are the published
/// system colours, and that exception was a decision for this profile. Text and lines keep the usual limits.
@Test func contrastOfTheRoundedProfile() throws {
    for (context, categories) in [("editorial", [3.52, 2.22, 2.30]), ("midnight", [5.26, 8.42, 7.62])] {
        let context = ["theme": context]
        let theme = try DiagramProfile.rounded.resolver().resolveStrict(context: context)
        let scales = try ChartScaleProfile.v1.binding().scales(for: .rounded, context: context)
        let paper = try #require(theme.color("component.canvas.fill"))
        func contrast(_ a: RGBColor, _ b: RGBColor) -> Double { ColorDifference.contrastRatio(ColorKit.Color(a), ColorKit.Color(b)) }
        for (color, expected) in zip(scales.categories, categories) {
            #expect(abs(contrast(color, paper) - expected) < 0.01, "\(hex(color)) \(contrast(color, paper))")
        }
        #expect(contrast(scales.gridLine, paper) >= 1.1 && contrast(scales.missing, paper) >= 1.1)
        #expect(contrast(scales.guideLine, paper) >= 3 && contrast(scales.referenceMark, paper) >= 4.5)
        for color in scales.sequentialMembers + scales.divergingMembers {
            #expect(ColorDifference.deltaE2000(ColorKit.Color(color), ColorKit.Color(scales.missing)) > 5, "\(hex(color))")
        }
        let shape = try DiagramProfile.rounded.styleBindings().shape(in: theme)
        let node = try #require(shape.node), ink = try #require(theme.color("component.nodeLabel.color"))
        #expect(contrast(ink, node.fill) >= 4.5)
    }
}

@Test func theGradientStartsLighterAndKeepsAlpha() throws {
    let shape = DiagramShape(markRadius: 0, markGap: 0, markGradient: 0.25, node: nil)
    #expect(shape.gradientStart(for: RGBColor(red: 0, green: 0.2, blue: 1, alpha: 0.5)) == RGBColor(red: 0.25, green: 0.4, blue: 1, alpha: 0.5))
}

@Test func aBrokenShapeIsAnError() throws {
    let good = try DiagramProfile.rounded.styleBindings(), theme = try DiagramProfile.rounded.resolver().resolveStrict()
    func fails(_ change: (inout StyleBindings, inout PortableTheme) -> Void) {
        var bindings = good, theme = theme
        change(&bindings, &theme)
        #expect(throws: DesignTokenError.self) { try bindings.shape(in: theme) }
    }
    for role in ["markRadius", "markGap", "markGradient", "nodeRadius", "nodeBorderWidth", "nodeFill"] {
        fails { bindings, _ in bindings.roleBindings[role] = nil }
        fails { bindings, _ in bindings.roleBindings[role] = "component.unknown" }
        fails { bindings, _ in bindings.roleBindings[role] = "component.axisLabel.typography" }
    }
    fails { $1.values["component.mark.gradient"] = .number(1.01) }
    fails { $1.values["component.mark.radius"] = .dimension(-1) }
    fails { $1.values["component.mark.gap"] = .dimension(.nan) }
}

/// White on blue, as in Apple's charts, and the text colour where white would be too weak.
@Test func wordsOnMarksAreWhiteWhereWhiteCanBeRead() throws {
    let bindings = try DiagramProfile.rounded.styleBindings()
    for (context, white) in [("editorial", [0, 3, 4, 7]), ("midnight", [0, 3, 4, 7])] {
        let theme = try DiagramProfile.rounded.resolver().resolveStrict(context: ["theme": context])
        for (i, fill) in bindings.categoricalPalette(in: theme).enumerated() {
            let word = try bindings.markLabelColor(on: fill, in: theme)
            #expect(hex(word) == (white.contains(i) ? "FFFFFF" : "1C1C1E"), "\(context) category \(i + 1)")
            #expect(ColorDifference.contrastRatio(ColorKit.Color(word), ColorKit.Color(fill)) >= 3)
        }
    }
}

@Test func wordsOnMarksFollowTheTheme() throws {
    let good = try DiagramProfile.rounded.styleBindings(), theme = try DiagramProfile.rounded.resolver().resolveStrict()
    let blue = try #require(theme.color("semantic.color.accent")), ink = try #require(theme.color("semantic.color.ink"))
    var changed = theme
    changed.values["component.markLabel.color"] = .color(RGBColor(red: 1, green: 1, blue: 0.8))
    #expect(try hex(good.markLabelColor(on: blue, in: changed)) == "FFFFCC")
    changed.values["component.markLabel.minimumContrast"] = .number(4.5)
    #expect(try good.markLabelColor(on: blue, in: changed) == ink)
    // Without the roles, as in `diagram-v1`, the stronger of text colour and background.
    let old = try DiagramProfile.v1.styleBindings(), classic = try DiagramProfile.v1.resolver().resolveStrict()
    for fill in old.categoricalPalette(in: classic) {
        #expect(try old.markLabelColor(on: fill, in: classic) == classic.color("component.canvas.fill"))
    }
    for role in ["markLabelColor", "markLabelContrast"] {
        for path in [nil, "component.unknown", "component.axisLabel.typography"] as [TokenPath?] {
            var bad = good
            bad.roleBindings[role] = path
            #expect(throws: DesignTokenError.self) { try bad.markLabelColor(on: blue, in: theme) }
        }
    }
    changed.values["component.markLabel.minimumContrast"] = .number(0.5)
    #expect(throws: DesignTokenError.self) { try good.markLabelColor(on: blue, in: changed) }
}
