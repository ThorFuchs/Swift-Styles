// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import DocumentStyles

/// Values for alerts and task boxes, which the document writer draws, and the Typst rules that came with them.
@Suite struct TypstElementsTests {
    static func entry(_ key: String, _ styles: [ThemeRoleStyle] = []) throws -> String {
        let source = try BoxStyleTests.typst(BoxStyleTests.theme(styles))
        let state = try #require(source.range(of: "  state(\"document-styles\", (:)).update((\n"))
        let line = source[state.upperBound...].split(separator: "\n").first { $0.hasPrefix("    \(key): ") }
        return String(try #require(line)).trimmingCharacters(in: .whitespaces)
    }

    @Test func alertsCarryTheirColorWithoutAnyThemeRule() throws {
        #expect(try Self.entry("alert-note")
            == "alert-note: (block: (stroke: (left: 2pt + c.alert-note), above: 12pt, below: 12pt), "
            + "title: (fill: c.alert-note)),")
    }

    @Test func alertsCarryBoxAndText() throws {
        let alert = ThemeRoleStyle(
            role: .alertWarning, fontRef: "font/a", foregroundRef: "color/bar", sizeRef: "scale/body",
            surfaceRef: "surface/a",
            box: .init(paddingInline: .token("scale/pad"), borderBottom: BoxStyleTests.bar, radius: .token("scale/line")))
        #expect(try Self.entry("alert-warning", [alert])
            == "alert-warning: (block: (fill: c.alert-warning-fill, inset: (x: 12pt, y: 8pt), "
            + "stroke: (bottom: 3pt + c.alert-warning-border-bottom, left: 2pt + c.alert-warning), radius: 3pt, "
            + "above: 12pt, below: 12pt), text: (font: (\"AAA\", \"Libertinus Serif\"), size: 12pt), "
            + "title: (fill: c.alert-warning)),")
    }

    @Test func anAlertCanLoseItsBar() throws {
        #expect(try Self.entry("alert-tip", [ThemeRoleStyle(role: .alertTip, box: .init(borderStart: .zero))])
            .contains("block: (stroke: none, "))
    }

    @Test func taskBoxesCarryColorSizeAndFill() throws {
        let box = ThemeRoleStyle(
            role: .checkedMarker, foregroundRef: "color/bar", sizeRef: "scale/body", surfaceRef: "surface/a")
        #expect(try Self.entry("task-checked", [box])
            == "task-checked: (paint: c.list-marker-checked, size: 12pt, fill: c.list-marker-checked-fill),")
    }

    @Test func aTableWithoutSpaceAboveKeepsTheGapOfTheText() throws {
        let source = try BoxStyleTests.typst(BoxStyleTests.theme([]))
        #expect(source.contains("  show table: set block(below: "))
        #expect(!source.contains("above: 0pt"))
    }

    @Test func aCellCoversItsRowAndARowItsTable() throws {
        func fill(_ roles: [DocumentStyleRole]) throws -> Bool {
            let source = try BoxStyleTests.typst(
                BoxStyleTests.theme(roles.map { ThemeRoleStyle(role: $0, surfaceRef: "surface/a") }))
            return source.contains("if y == 0 { c.table-header-row-fill } else { c.table-body-cell-fill }")
        }
        #expect(try fill([.table, .tableHeaderRow, .tableBodyRow, .tableBodyCell]))
        #expect(try !fill([.table, .tableBodyRow]))
    }

    @Test func numbersReachListsThatNameTheirPattern() throws {
        let source = try BoxStyleTests.typst(BoxStyleTests.theme([
            ThemeRoleStyle(role: .orderedMarker, foregroundRef: "color/bar", marker: .upperRoman)
        ]))
        for end in [".", ")"] {
            #expect(source.contains(
                "show enum.where(numbering: \"1\(end)\"): it => enum(numbering: "
                    + "n => text(fill: c.list-marker-ordered)[#numbering(\"I\(end)\", n)], "
                    + "start: it.start, tight: it.tight, ..it.children)"))
        }
    }

    @Test func listItemsStyleTheWholeList() throws {
        let source = try BoxStyleTests.typst(BoxStyleTests.theme([
            ThemeRoleStyle(role: .listItem, foregroundRef: "color/bar")
        ]))
        #expect(source.contains("show list: set text(fill: c.list-item)"))
        #expect(source.contains("show enum: set text(fill: c.list-item)"))
        #expect(!source.contains("show list.item"), "Typst never runs a rule for an item")
    }

    @Test func theLineAboveTheFootnotesIsInTheColorForRules() throws {
        let source = try BoxStyleTests.typst(BoxStyleTests.theme([]))
        #expect(source.contains("set footnote.entry(separator: line(length: 30%, stroke: 0.5pt + c.rule))"))
    }
}
