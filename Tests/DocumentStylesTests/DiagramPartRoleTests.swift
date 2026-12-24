// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// The roles for nodes, edges, notes and the other parts of a diagram.
@Suite struct DiagramPartRoleTests {
    static let parts = DocumentStyleRole.allCases.filter(\.isDiagramPart)

    @Test func theNamesAreThoseOfTheDiagramContract() {
        #expect(Self.parts.compactMap(\.diagramPart)
            == ["node", "edge", "edge-label", "group", "note", "title", "axis", "legend"])
        #expect(!DocumentStyleRole.diagram.isDiagramPart && DocumentStyleRole.diagram.diagramPart == nil)
        #expect(!DocumentStyleRole.diagramNode.isFigure)
    }

    @Test func aPartNeedsFormat6AndOthersKeepTheirs() throws {
        let node = BoxStyleTests.theme([
            ThemeRoleStyle(role: .diagramNode, surfaceRef: "surface/a", box: .init(border: BoxStyleTests.bar))
        ])
        #expect(node.formatVersion == 6)
        #expect(try StyleTheme.decode(node.jsonData()) == node)
        var old = node
        old.formatVersion = 5
        #expect(throws: StyleThemeError.invalidIdentity) { try old.validated() }

        #expect(BoxStyleTests.theme([ThemeRoleStyle(role: .diagram, surfaceRef: "surface/a")]).formatVersion == 4)
        #expect(BoxStyleTests.theme([ThemeRoleStyle(role: .quote, box: .init(radius: .zero))]).formatVersion == 5)
    }

    @Test func thePartResolvesInBothModes() throws {
        let theme = try ResolvedTheme(BoxStyleTests.theme([ThemeRoleStyle(
            role: .diagramNode, surfaceRef: "surface/a",
            box: .init(border: BoxStyleTests.bar, radius: .token("scale/line")))]))
        for (mode, color, fill) in [(theme.light, "#0B6E75", "#F0F0F0"), (theme.dark, "#5CC8CF", "#101010")] {
            let node = mode.style(for: .diagramNode)
            #expect(node.box.line == .line(width: ThemeLength(4), color: ThemeColorValue(hex: color)!, style: .solid))
            #expect(node.box.radius == ThemeLength(4))
            #expect(node.surface == .solid(ThemeColorValue(hex: fill)!))
            // What a theme doesn't set stays open, so the part follows the diagram.
            let note = mode.style(for: .diagramNote)
            #expect(note.foreground == nil && note.size == nil && note.surface == nil && note.box.isEmpty)
        }
    }

    @Test func aPartHasOneLineAndNoPadding() {
        for box in [
            SemanticBoxBindings(borderTop: BoxStyleTests.bar), SemanticBoxBindings(paddingInline: .zero),
            SemanticBoxBindings(
                borderTop: BoxStyleTests.bar, borderEnd: BoxStyleTests.bar, borderBottom: .zero,
                borderStart: BoxStyleTests.bar),
        ] {
            #expect(throws: StyleThemeError.invalidRole("diagram.node")) {
                try BoxStyleTests.theme([ThemeRoleStyle(role: .diagramNode, box: box)]).validated()
            }
        }
    }

    /// A style sheet and a Typst module can't reach into a drawing.
    @Test func otherTargetsLeaveThePartsToTheEngine() throws {
        for role in Self.parts {
            for property in DocumentStyleProperty.allCases where role.properties.contains(property) {
                for target in [ThemeTarget.css, .typst, .latex] {
                    guard case .external? = target.support(for: property, of: role) else {
                        Issue.record("\(target.rawValue) \(role.rawValue).\(property.rawValue) isn't external")
                        continue
                    }
                }
            }
        }
    }
}
