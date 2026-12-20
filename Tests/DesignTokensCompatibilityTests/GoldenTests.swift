// SPDX-License-Identifier: Apache-2.0
// The facade under trait FontResolution against the published product at main
// c8b2f10: Golden/main-c8b2f10.txt was written by Baseline (tools 6.0 control).
#if canImport(Typography)
import ColorKit
import DesignTokens
import Foundation
import Testing
import Typography

private func golden() throws -> String {
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    while dir.path != "/" {
        let candidate = dir.appendingPathComponent("Golden/main-c8b2f10.txt")
        if FileManager.default.fileExists(atPath: candidate.path) { return try String(contentsOf: candidate, encoding: .utf8) }
        dir.deleteLastPathComponent()
    }
    throw CocoaError(.fileNoSuchFile)
}

@Test func codableSamplesAreByteIdenticalToMain() throws {
    let expected = try golden()
    let actual = try GoldenSamples.render()
    #expect(actual.split(separator: "\n").count == expected.split(separator: "\n").count)
    for (a, e) in zip(actual.split(separator: "\n"), expected.split(separator: "\n")) {
        #expect(a == e)
    }
    #expect(Data(actual.utf8) == Data(expected.utf8))
}

@Test func goldenDecodesIntoTheFacadeTypes() throws {
    for line in try golden().split(separator: "\n") where line.hasPrefix("value.") {
        let json = line.split(separator: " ", maxSplits: 1)[1]
        let value = try JSONDecoder().decode(TokenValue.self, from: Data(json.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(value), as: UTF8.self) == String(json))
    }
}

@Test func publishedSpellingsStillCompile() throws {
    // Main's ThemeTests, unchanged.
    let theme = Theme(name: "editorial", values: [
        "color.accent": .color(RGBColor(hex: "#c0392b")!),
        "font.body": .font(FontReference(family: "inter")),
    ])
    #expect(theme["color.accent"] == .color(RGBColor(hex: "#c0392b")!))
    #expect(theme["font.body"] == .font(FontReference(family: "inter")))
    #expect(theme["space.unknown"] == nil)
    #expect(TokenPath("a.b.c").components == ["a", "b", "c"])
    // Module-qualified names resolve through the re-export.
    let path: DesignTokens.TokenPath = "font.body"
    let style: DesignTokens.TypographyStyle? = try DesignTokens.DTCGResolver.candidate().resolve()
        .typography("component.axisLabel.typography")
    #expect(path.description == "font.body" && style?.fontFamily == "Liberation Sans")
    // The portable bridge is lossless except for .font, which the resolver never yields.
    #expect(TokenValue.font(FontReference(family: "inter")).portable == nil)
    #expect(TokenValue(.fontFamily("Inter")) == .fontFamily("Inter"))
}
#endif
