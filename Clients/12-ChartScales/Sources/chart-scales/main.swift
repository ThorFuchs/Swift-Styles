// SPDX-License-Identifier: Apache-2.0
// Chart scale colours from outside the package. Prints one line per context in the form of
// Docs/ChartScales/values.tsv, which a chart package can use as expected values.
import DesignTokensCore
import Foundation
#if FontResolution
import DesignTokens
#endif

var failures = 0
@MainActor func check(_ ok: Bool, _ name: String) {
    FileHandle.standardError.write(Data((ok ? "PASS \(name)\n" : "FAIL \(name)\n").utf8))
    if !ok { failures += 1 }
}
@MainActor func refuses(_ error: ChartScaleError, _ name: String, _ body: () throws -> Void) {
    do { try body(); check(false, name) } catch let found { check(found as? ChartScaleError == error, name) }
}

let binding = try ChartScaleProfile.v1.binding()
let profile = DiagramProfile.v1
for context in ["editorial", "midnight"] {
    let scales = try binding.scales(for: profile, context: ["theme": context])
    let colors = scales.categories + scales.sequentialMembers + scales.divergingMembers
        + [scales.missing, scales.gridLine, scales.guideLine, scales.referenceMark]
    print(context + "\t" + colors.map { c in
        [c.red, c.green, c.blue].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }.joined(separator: " "))

    // The chart brings its own domain. Zero, missing and too large are three different answers.
    let domain = try ChartDomain.sequential(from: 0, to: 40)
    check(try scales.color(0, on: domain) == scales.sequentialMembers.first, "\(context): zero is the lowest value")
    check(try scales.color(nil, on: domain) == scales.missing, "\(context): no observation is the missing colour")
    refuses(.outOfDomain(41), "\(context): a value outside the domain is refused") { _ = try scales.color(41, on: domain) }
    refuses(.categoricalOverflow(requested: 4, capacity: 3), "\(context): a fourth category is refused") { _ = try scales.categorical(count: 4) }
    check(scales.identity.contains(";\(context);"), "\(context): the cache key names the context")
}
refuses(.unsupportedContext("theme=noon"), "an unknown context is refused") { _ = try binding.scales(for: profile, context: ["theme": "noon"]) }
exit(failures == 0 ? 0 : 1)
