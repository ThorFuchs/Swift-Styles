// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import PetrolScenario
import Testing

private let example = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples/Petrol")

private func temporary() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("petrol-client-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func scenarioRunsOfflineWithoutAFontProvider() throws {
    let out = try temporary()
    defer { try? FileManager.default.removeItem(at: out) }
    let summary = try PetrolScenario.run(example: example, output: out, fontRoot: nil)
    #expect(summary.failures.isEmpty, "\(summary.lines)")
    // Without verified bytes a strict export is refused in every step.
    #expect(summary.steps.values.allSatisfy { $0["light.strict"] == "refused" && $0["dark.strict"] == "refused" })
    for step in ["0-original", "1-edited", "2-tile"] {
        for file in ["light.css", "dark.css", "theme.typ", "style.typ", "protocol.json", "sample-light.typ"] {
            #expect(FileManager.default.fileExists(atPath: out.appendingPathComponent("\(step)/\(file)").path))
        }
    }
}

@Test func wrongFontBytesAreNotAccepted() throws {
    let out = try temporary(), fonts = try temporary()
    defer { try? FileManager.default.removeItem(at: out); try? FileManager.default.removeItem(at: fonts) }
    let file = fonts.appendingPathComponent("Sources/Fonts/Resources/Fonts/SourceSans3/SourceSans3-Regular.otf")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not the bound face".utf8).write(to: file)
    let summary = try PetrolScenario.run(example: example, output: out, fontRoot: fonts)
    // Regular has the wrong bytes; Bold and Italic are absent from this checkout.
    #expect(summary.failures == ["font file source-sans-3/regular digest", "font file source-sans-3/bold present",
                                 "font file source-sans-3/italic present"])
    #expect(summary.steps["0-original"]?["light.strict"] == "refused")
    #expect(!FileManager.default.fileExists(atPath: out.appendingPathComponent("fonts/SourceSans3-Regular.otf").path))
}

@Test func editsReachTextAndTileChannel() throws {
    let out = try temporary()
    defer { try? FileManager.default.removeItem(at: out) }
    let summary = try PetrolScenario.run(example: example, output: out, fontRoot: nil)
    let dark1 = try String(contentsOf: out.appendingPathComponent("1-edited/dark.css"), encoding: .utf8)
    let dark0 = try String(contentsOf: out.appendingPathComponent("0-original/dark.css"), encoding: .utf8)
    #expect(dark0.contains("color: #F5F9F9;") && dark1.contains("color: #CFE7E9;"))
    // The pattern has its own color: the ink edit reaches the text, not the tile channel.
    #expect(!dark1.lowercased().contains("%23cfe7e9") && dark1.lowercased().contains("%233a6268"))
    let style2 = try String(contentsOf: out.appendingPathComponent("2-tile/style.typ"), encoding: .utf8)
    #expect(style2.contains("polygon"))  // stripes.diagonal geometry, not dots
    #expect(summary.steps["1-edited"]?["light.paint"] == summary.steps["0-original"]?["light.paint"])
}
