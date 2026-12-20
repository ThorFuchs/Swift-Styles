// SPDX-License-Identifier: Apache-2.0
// The way back to a plain DocumentStyles theme. The theme keeps resolved values per role; the
// style project keeps the rest. Export never changes the project's source files.
import DocumentStyles
import Foundation

/// A DocumentStyles theme written from a style project, with what the theme cannot hold.
public struct LegacyThemeExport: Sendable {
    /// The theme as DocumentStyles stores it (`formatVersion` 4).
    public var data: Data
    /// One line per property the theme drops, sorted. The project sources keep all of them.
    public var lost: [String]
}

extension CompiledStyleProject {
    /// Writes the generated theme in DocumentStyles' own format and lists what is lost on the way.
    /// The result resolves to the same roles and the same `styleIdentity`.
    public func legacyThemeExport() throws -> LegacyThemeExport {
        let data = try theme.validated().jsonData()
        var lost: Set<String> = [
            "tokens: DTCG source, aliases and the mode modifier (the theme keeps resolved light and dark values)",
            "styles: reusable styles and their inheritance (the theme keeps one style per role)",
            "targets: CSS px per rem and Typst pt per px (the theme uses DocumentStyles' defaults)",
        ]
        for (selector, binding) in boundFaces {
            lost.insert("font \(selector): \(binding.provider)@\(binding.revision.prefix(12)) \(binding.faceID) "
                + "index \(binding.faceIndex) sha256 \(binding.sha256.prefix(12)) (the theme keeps the family name)")
        }
        for use in tiles {
            let channels = use.paint.channels.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.description)" }
            var line = "surface \(use.binding): \(use.pattern.id) \(use.pattern.key) cell \(use.paint.cell.description), "
                + channels.joined(separator: ", ")
            if let fallback = use.paint.fallback { line += ", fallback \(fallback.description)" }
            lost.insert(line + " (the theme keeps a solid color)")
        }
        return LegacyThemeExport(data: data, lost: lost.sorted())
    }
}
