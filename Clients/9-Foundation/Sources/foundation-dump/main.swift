// SPDX-License-Identifier: Apache-2.0
// Writes every resolved foundation token in both modes as JSON: path → value, sorted.
import DesignTokensCore
import Foundation

func encode(_ value: PortableTokenValue) -> Any {
    switch value {
    case .color(let c): ["colorSpace": "srgb", "components": [c.red, c.green, c.blue], "alpha": c.alpha]
    case .dimension(let px): ["value": px, "unit": "px"]
    case .number(let n): n
    case .fontFamily(let name): name
    case .fontWeight(let weight): weight
    case .typography(let t): ["fontFamily": t.fontFamily, "fontSize": t.fontSize, "fontWeight": t.fontWeight,
                              "letterSpacing": t.letterSpacing, "lineHeight": t.lineHeight]
    default: "\(value)"
    }
}

let resolver = try DTCGResolver.foundationWithColorCatalog()
var out: [String: Any] = [:]
for mode in ["light", "dark"] {
    let theme = try resolver.resolveStrict(context: ["mode": mode])
    out[mode] = Dictionary(uniqueKeysWithValues: theme.values.map { ($0.key.description, encode($0.value)) })
}
let data = try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .prettyPrinted])
FileHandle.standardOutput.write(data)
