// SPDX-License-Identifier: Apache-2.0
import ColorKit
@testable import DesignTokensCore
import Foundation
import Testing

private let contexts: [[String: String]] = [[:], ["theme": "editorial"], ["theme": "midnight"]]

private func scales(_ context: [String: String] = [:]) throws -> ChartScales {
    try ChartScaleProfile.v1.binding().scales(for: .v1, context: context)
}
private func kit(_ c: RGBColor) -> ColorKit.Color { ColorKit.Color(c) }
private func lightness(_ c: RGBColor) -> Double { kit(c).components(in: .oklab)[0] }
private func hex(_ c: RGBColor) -> String {
    [c.red, c.green, c.blue].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
}

/// The published values. Another value needs a new case of `ChartScaleProfile`.
@Test func chartScalesKeepTheirPublishedValues() throws {
    let day = try scales(), night = try scales(["theme": "midnight"])
    #expect(try scales(["theme": "editorial"]).categories == day.categories)
    #expect(try ChartScaleProfile.v1.binding().categorical.members == DiagramProfile.v1.styleBindings().palette.categorical)
    for s in [day, night] {
        #expect(s.sequentialMembers.map(hex) == night.sequentialMembers.map(hex))
        #expect(try s.sequential(at: 0) == s.sequentialMembers[0] && s.sequential(at: 1) == s.sequentialMembers[4])
        #expect(try s.diverging(at: -1) == s.divergingMembers[0] && s.diverging(at: 0) == s.divergingMembers[3] && s.diverging(at: 1) == s.divergingMembers[6])
    }
    let row = { (s: ChartScales) in (s.categories + s.sequentialMembers + s.divergingMembers + [s.missing, s.gridLine, s.guideLine, s.referenceMark]).map(hex).joined(separator: " ") }
    let recorded = try String(contentsOf: URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/ChartScales/values.tsv").standardized, encoding: .utf8)
    #expect(recorded == "editorial\t\(row(day))\nmidnight\t\(row(night))\n")
}

@Test func chartScalesAreChosenByName() throws {
    #expect(String(decoding: try JSONEncoder().encode([ChartScaleProfile.v1]), as: UTF8.self) == #"["chart-scales-v1"]"#)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode([ChartScaleProfile].self, from: Data(#"["chart-scales-v2"]"#.utf8)) }
    let binding = try ChartScaleProfile.v1.binding()
    #expect(try JSONDecoder().decode(ChartScaleBinding.self, from: JSONEncoder().encode(binding)) == binding)
}

@Test func missingZeroAndWrongValuesAreDifferentThings() throws {
    for context in contexts {
        let s = try scales(context), rising = try ChartDomain.sequential(from: 0, to: 8), signed = try ChartDomain.diverging(around: 0, extent: 8)
        #expect(try s.color(nil, on: rising) == s.missing && s.color(nil, on: signed) == s.missing)
        #expect(try s.color(0, on: rising) == s.sequentialMembers[0] && s.color(0, on: signed) == s.divergingMembers[3])
        // They also look different.
        for color in s.sequentialMembers + s.divergingMembers { #expect(ColorDifference.deltaE2000(kit(color), kit(s.missing)) > 5, "\(context) \(hex(color))") }
        for domain in [rising, signed] {
            #expect(throws: ChartScaleError.outOfDomain(8.01)) { try s.color(8.01, on: domain) }
            for bad in [Double.nan, .infinity, -.infinity] { #expect(throws: ChartScaleError.invalidValue) { try s.color(bad, on: domain) } }
        }
        #expect(throws: ChartScaleError.positionOutOfRange) { try s.sequential(at: 1.001) }
        #expect(throws: ChartScaleError.positionOutOfRange) { try s.diverging(at: .nan) }
    }
}

@Test func theAnalysisSuppliesTheDomain() throws {
    let ratio = try ChartDomain.diverging(around: 0.1, extent: 0.7)
    #expect(try ratio.position(of: 0.1) == 0 && ratio.position(of: ratio.lower) == -1 && ratio.position(of: ratio.upper) == 1)
    #expect(try abs(ratio.position(of: 0.45) + ratio.position(of: -0.25)) < 1e-12)
    #expect(try ChartDomain.sequential(from: -4, to: 4).position(of: 0) == 0.5)
    for (a, b) in [(1.0, 1.0), (2, 1), (.nan, 1), (0, .infinity), (-Double.greatestFiniteMagnitude, .greatestFiniteMagnitude)] {
        #expect(throws: ChartScaleError.invalidDomain) { try ChartDomain.sequential(from: a, to: b) }
    }
    for (c, e) in [(0.0, 0.0), (0, -1), (.infinity, 1), (0, .nan), (1e300, 1)] {
        #expect(throws: ChartScaleError.invalidDomain) { try ChartDomain.diverging(around: c, extent: e) }
    }
}

@Test func aFourthCategoryIsRefused() throws {
    let s = try scales()
    #expect(try s.categorical(count: 3) == s.categories && s.categorical(count: 0).isEmpty)
    #expect(s.binding.categorical.capacity == 3)
    #expect(throws: ChartScaleError.categoricalOverflow(requested: 4, capacity: 3)) { try s.categorical(count: 4) }
    #expect(throws: ChartScaleError.categoricalOverflow(requested: -1, capacity: 3)) { try s.categorical(count: -1) }
}

/// One failing binding for every unsupported case.
@Test func unsupportedBindingsAreRefused() throws {
    let good = try ChartScaleProfile.v1.binding()
    func check(_ error: ChartScaleError, _ change: (inout ChartScaleBinding) -> Void) {
        var bad = good
        change(&bad)
        #expect(throws: error) { try bad.scales(for: .v1) }
    }
    check(.unsupportedBinding("chart-scales-v9", version: 1)) { $0.id = "chart-scales-v9" }
    check(.unsupportedBinding("chart-scales-v1", version: 2)) { $0.version = 2 }
    #expect(throws: ChartScaleError.unsupportedProfile("diagram-rounded-v1")) {
        var old = good
        old.diagramProfiles = ["diagram-v1"]
        _ = try old.scales(for: .rounded)
    }
    check(.unsupportedProfile("diagram-v1")) { $0.diagramProfiles = [] }
    check(.changedPalette("sequential.teal")) { $0.sequential.tokens = ["semantic.color.accent"] }
    check(.changedPalette("sequential.teal")) { $0.sequential.tokens = Array(repeating: "semantic.color.accent", count: 4) }
    check(.unresolvedRole("semantic.color.unknown")) { $0.sequential.tokens = ["semantic.color.accent", "semantic.color.unknown"] }
    check(.changedPalette("diverging.blue-orange")) { $0.diverging.tokens = ["semantic.color.accent", "semantic.color.warm"] }
    check(.missingPalette("sequential.unknown")) { $0.sequential.palette = "sequential.unknown" }
    check(.wrongKind("diverging.blue-orange", expected: "sequential", found: "diverging")) { $0.sequential.palette = "diverging.blue-orange" }
    check(.wrongKind("sequential.teal", expected: "diverging", found: "sequential")) { $0.diverging.palette = "sequential.teal" }
    check(.changedPalette("sequential.teal")) { $0.sequential.members = 9 }
    check(.changedPalette("diverging.blue-orange")) { $0.diverging.centerIndex = 2 }
    check(.incompleteCategories) { $0.categorical.members = [] }
    check(.incompleteCategories) { $0.categorical.members[1] = $0.categorical.members[0] }
    check(.unresolvedRole("semantic.color.unknown")) { $0.categorical.members.append("semantic.color.unknown") }
    for role in [\ChartScaleBinding.missing, \.gridLine, \.guideLine, \.referenceMark] {
        check(.unresolvedRole("semantic.color.unknown")) { $0[keyPath: role] = "semantic.color.unknown" }
        // A width is no colour.
        check(.unresolvedRole("component.edge.width")) { $0[keyPath: role] = "component.edge.width" }
    }
    #expect(throws: ChartScaleError.unsupportedContext("theme=noon")) { try good.scales(for: .v1, context: ["theme": "noon"]) }
    #expect(throws: ChartScaleError.unsupportedContext("density=compact")) { try good.scales(for: .v1, context: ["density": "compact"]) }
    let json = String(decoding: try JSONEncoder().encode(good), as: UTF8.self)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(ChartScaleBinding.self, from: Data(json.replacingOccurrences(of: "\"reject\"", with: "\"cycle\"").utf8)) }
}

@Test func theIdentityNamesEveryColour() throws {
    let keys = try contexts.map { try scales($0).identity }
    #expect(Set(keys).count == 3 && keys.allSatisfy { $0.hasPrefix("chart-scales-v1/1;diagram-v1;") })
    #expect(try scales().identity == keys[0])
}

/// The profile alone still knows nothing about scales, and its own values do not change.
@Test func chartScalesDoNotTouchTheDiagramProfile() throws {
    for context in contexts {
        let theme = try DiagramProfile.v1.resolver().resolveStrict(context: context), s = try scales(context)
        #expect(try DiagramProfile.v1.styleBindings().categoricalPalette(in: theme) == s.categories)
    }
    #expect(try DiagramProfile.v1.styleBindings().roleBindings["missing"] == nil)
}

/// Lightness in OKLab falls along the sequential scale, and falls from the centre to both ends of the diverging one.
@Test func scalesAreMonotonic() throws {
    let s = try scales(), steps = Array(stride(from: 0.0, through: 1.0, by: 0.01))
    func falls(_ values: [Double]) -> Bool { zip(values, values.dropFirst()).allSatisfy { $0 > $1 } }
    #expect(falls(try steps.map { lightness(try s.sequential(at: $0)) }))
    #expect(falls(try steps.map { lightness(try s.diverging(at: $0)) }))
    #expect(falls(try steps.map { lightness(try s.diverging(at: -$0)) }))
}

/// Measured on the actual background of each context, with the smallest accepted value. Docs/ChartScales.md lists the numbers.
@Test func linesAndCategoriesCanBeSeen() throws {
    var report = ["theme\tmeasure\tvalue"]
    func note(_ theme: String, _ name: String, _ value: Double) { report.append("\(theme)\t\(name)\t\(String(format: "%.2f", value))") }
    for context in contexts.dropFirst() {
        let s = try scales(context), name = context["theme"] ?? ""
        let theme = try DiagramProfile.v1.resolver().resolveStrict(context: context)
        let paper = try #require(theme.color("component.canvas.fill"))
        func contrast(_ c: RGBColor) -> Double { ColorDifference.contrastRatio(kit(c), kit(paper)) }
        for (role, color, least) in [("gridLine", s.gridLine, 1.1), ("guideLine", s.guideLine, 3), ("referenceMark", s.referenceMark, 4.5), ("missing", s.missing, 1.1)] {
            note(name, "contrast \(role)", contrast(color))
            #expect(contrast(color) >= least, "\(name) \(role): \(contrast(color))")
        }
        for (i, color) in s.categories.enumerated() {
            note(name, "contrast category \(i + 1)", contrast(color))
            #expect(contrast(color) >= 3, "\(name) category \(i): \(contrast(color))")
        }
        note(name, "contrast sequential lowest", contrast(s.sequentialMembers[0]))
        note(name, "contrast sequential highest", contrast(s.sequentialMembers[4]))
        for sight in Sight.allCases {
            func nearest(_ colors: [RGBColor]) -> Double {
                let seen = colors.map { kit(sight.see($0)) }
                return seen.indices.flatMap { i in seen.indices.filter { $0 > i }.map { ColorDifference.deltaE2000(seen[i], seen[$0]) } }.min() ?? 0
            }
            note(name, "ΔE2000 categories, \(sight.rawValue)", nearest(s.categories))
            if name == "editorial" {
                note("both", "ΔE2000 sequential members, \(sight.rawValue)", nearest(s.sequentialMembers))
                note("both", "ΔE2000 diverging members, \(sight.rawValue)", nearest(s.divergingMembers))
            }
        }
        #expect(ColorDifference.deltaE2000(kit(s.gridLine), kit(s.referenceMark)) > 10)
    }
    let text = report.joined(separator: "\n") + "\n"
    let file = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/ChartScales/measurements.tsv").standardized
    #expect(try String(contentsOf: file, encoding: .utf8) == text, "\(text)")
}

private func rounded(_ context: [String: String] = [:]) throws -> ChartScales {
    try ChartScaleProfile.rounded.binding().scales(for: .rounded, context: context)
}

/// The published values, and the scale of numbers equal to the one Swift Charts draws on macOS 26, measured on 2026-12-25.
@Test func roundedScalesKeepTheirPublishedValues() throws {
    #expect(try ChartScaleProfile.recommended(for: .rounded) == .rounded && ChartScaleProfile.recommended(for: .v1) == .v1)
    #expect(try ChartScaleProfile.rounded.binding().categorical.members == DiagramProfile.rounded.styleBindings().palette.categorical)
    let day = try rounded(), night = try rounded(["theme": "midnight"])
    #expect(day.sequentialMembers.map(hex) == ["d3e7ff", "c2deff", "b2d5ff", "a1ccff", "90c3ff", "7fbaff", "6db0ff", "5aa7ff", "469dff", "2e93ff", "0088ff"])
    #expect(night.sequentialMembers.map(hex) == ["080e21", "0c1933", "0f2547", "11315c", "133d71", "144a87", "14589e", "1266b5", "0f74cd", "0a82e6", "0091ff"])
    let row = { (s: ChartScales) in (s.categories + s.sequentialMembers + s.divergingMembers + [s.missing, s.gridLine, s.guideLine, s.referenceMark]).map(hex).joined(separator: " ") }
    let file = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/ChartScales/rounded-values.tsv").standardized
    let text = "editorial\t\(row(day))\nmidnight\t\(row(night))\n"
    #expect(try String(contentsOf: file, encoding: .utf8) == text, "\(text)")
    #expect(throws: ChartScaleError.unsupportedProfile("diagram-v1")) { try ChartScaleProfile.rounded.binding().scales(for: .v1) }
    #expect(try JSONDecoder().decode(ChartScaleBinding.self, from: JSONEncoder().encode(day.binding)) == day.binding)
}

@Test func eightRoundedCategoriesAndNoNinth() throws {
    for context in contexts {
        let s = try rounded(context)
        #expect(try s.categorical(count: 8) == s.categories && Set(s.categories).count == 8)
        #expect(throws: ChartScaleError.categoricalOverflow(requested: 9, capacity: 8)) { try s.categorical(count: 9) }
    }
}

/// Away from the background the scale gets stronger with every step: darker on light, lighter on dark.
@Test func roundedScalesAreMonotonic() throws {
    let steps = Array(stride(from: 0.0, through: 1.0, by: 0.01))
    for (theme, sign) in [("editorial", -1.0), ("midnight", 1.0)] {
        let s = try rounded(["theme": theme])
        func rises(_ values: [RGBColor]) -> Bool { zip(values, values.dropFirst()).allSatisfy { (lightness($1) - lightness($0)) * sign > 0 } }
        #expect(rises(try steps.map(s.sequential)))
        #expect(rises(try steps.map(s.diverging)))
        #expect(rises(try steps.map { try s.diverging(at: -$0) }))
        // Equal distances from the centre look about equally strong.
        #expect(abs(lightness(s.divergingMembers[0]) - lightness(s.divergingMembers[10])) < 0.08)
        for color in s.sequentialMembers + s.divergingMembers { #expect(ColorDifference.deltaE2000(kit(color), kit(s.missing)) > 5, "\(theme) \(hex(color))") }
    }
}

/// Docs/ChartScales.md explains the numbers. They are measurements and no approval: Apple's colours are not made for
/// colour vision deficiencies, so categories always need a second mark.
@Test func roundedCategoriesAreMeasured() throws {
    var report = ["theme\tmeasure\tvalue"]
    for name in ["editorial", "midnight"] {
        let s = try rounded(["theme": name]), theme = try DiagramProfile.rounded.resolver().resolveStrict(context: ["theme": name])
        let paper = try #require(theme.color("component.canvas.fill"))
        func note(_ measure: String, _ value: Double) { report.append("\(name)\t\(measure)\t\(String(format: "%.2f", value))") }
        for (i, color) in s.categories.enumerated() { note("contrast category \(i + 1)", ColorDifference.contrastRatio(kit(color), kit(paper))) }
        for sight in Sight.allCases {
            for count in 3...8 {
                let seen = s.categories.prefix(count).map { kit(sight.see($0)) }
                let nearest = seen.indices.flatMap { i in seen.indices.filter { $0 > i }.map { ColorDifference.deltaE2000(seen[i], seen[$0]) } }.min() ?? 0
                note("ΔE2000 first \(count) categories, \(sight.rawValue)", nearest)
                if sight == .full { #expect(nearest > 15, "\(name) \(count)") }
            }
            let ends = [s.divergingMembers[0], s.divergingMembers[10]].map { kit(sight.see($0)) }
            note("ΔE2000 diverging ends, \(sight.rawValue)", ColorDifference.deltaE2000(ends[0], ends[1]))
            #expect(ColorDifference.deltaE2000(ends[0], ends[1]) > 40)
        }
    }
    let text = report.joined(separator: "\n") + "\n"
    let file = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/ChartScales/rounded-measurements.tsv").standardized
    #expect(try String(contentsOf: file, encoding: .utf8) == text, "\(text)")
}

/// Simulated full colour vision deficiencies, Machado, Oliveira and Fernandes 2009, in linear sRGB. A measurement, no approval.
private enum Sight: String, CaseIterable {
    case full = "full colour vision", protan, deutan, tritan

    func see(_ c: RGBColor) -> RGBColor {
        let m: [[Double]] = switch self {
        case .full: [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        case .protan: [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]]
        case .deutan: [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]]
        case .tritan: [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]]
        }
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func encoded(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        let rgb = [c.red, c.green, c.blue].map(linear)
        let out = m.map { row in encoded(min(1, max(0, zip(row, rgb).reduce(0) { $0 + $1.0 * $1.1 }))) }
        return RGBColor(red: out[0], green: out[1], blue: out[2])
    }
}
