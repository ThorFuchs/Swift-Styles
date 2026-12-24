// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import DocumentStyleTokens
import Foundation
import Testing

/// A style that reaches CSS and not Typst shows up in the output of that target and in the Style Studio preview.
@Test func aDroppedPropertyIsAWarningOfItsTarget() throws {
    var sources = try Petrol.sources()
    try sources.styles.set(["assignments", "list.task-item"], to: .string("prose"))
    let compiled = try sources.compile()
    let code = "property-not-supported"

    let typst = try compiled.typst(availableFamilies: ["Source Sans 3"]).theme.diagnostics.filter { $0.code == code }
    #expect(typst.contains { $0.subject == "list.task-item.foreground" })
    #expect(typst.contains { $0.subject == "list.task-item.leading" })
    #expect(typst.allSatisfy { $0.severity == .warning && $0.target == "typst" && !$0.detail.isEmpty })
    #expect(try !compiled.css(mode: .light).diagnostics.contains { $0.code == code })

    let library = try StyleLibrary.create(at: try Petrol.temporaryDirectory())
    try library.add("petrol", sources: sources)
    try library.assign("report", to: "petrol")
    let preview = try library.session(for: "report").preview()
    #expect(preview.diagnostics.contains { $0.code == code && $0.subject == "list.task-item.foreground" })
    #expect(preview.canApply)
}

@Test func petrolLosesNothing() throws {
    let compiled = try Petrol.compile()
    let outputs = try compiled.typst(availableFamilies: ["Source Sans 3"]).theme.diagnostics
        + compiled.css(mode: .light).diagnostics
    #expect(!outputs.contains { $0.code == "property-not-supported" })
}
