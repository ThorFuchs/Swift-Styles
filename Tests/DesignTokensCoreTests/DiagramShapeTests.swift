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
        #expect(bindings.categoricalPalette(in: theme).map(hex) == (dark ? ["0091FF", "30D158", "FF9230"] : ["0088FF", "34C759", "FF8D28"]))
        #expect(theme.color("component.canvas.fill").map(hex) == (dark ? "1C1C1E" : "FFFFFF"))
        for role in bindings.typographyRoles {
            #expect(theme.typography(role) == TypographyStyle(fontFamily: "Inter", fontSize: 16, fontWeight: 400, letterSpacing: 0, lineHeight: 1.25))
        }
    }
}

/// A renderer can switch the profile without knowing another role, context or token.
@Test func theRoundedProfileHasEveryRoleAndTokenOfTheOlderOne() throws {
    let old = try DiagramProfile.v1.styleBindings(), new = try DiagramProfile.rounded.styleBindings()
    #expect(new.typographyRoles == old.typographyRoles && new.palette == old.palette && new.dataProtection == old.dataProtection)
    #expect(old.roleBindings.allSatisfy { new.roleBindings[$0.key] == $0.value })
    for context in contexts {
        let before = try DiagramProfile.v1.resolver().resolveStrict(context: context), after = try DiagramProfile.rounded.resolver().resolveStrict(context: context)
        #expect(Set(before.values.keys).isSubset(of: after.values.keys))
        let scales = try ChartScaleProfile.v1.binding().scales(for: .rounded, context: context)
        #expect(scales.categories == new.categoricalPalette(in: after) && scales.diagramProfile == .rounded)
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
