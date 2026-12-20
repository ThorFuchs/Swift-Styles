// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation

/// The public Petrol example in `Examples/Petrol`.
enum Petrol {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Examples/Petrol")
    static let resolverURL = directory.appendingPathComponent("petrol.resolver.json")
    static let resourcesURL = directory.appendingPathComponent("petrol.resources.json")
    static let stylesURL = directory.appendingPathComponent("petrol.styles.json")

    static func sources() throws -> StyleProjectSources {
        try StyleProjectSources(
            resolver: Data(contentsOf: resolverURL), resources: Data(contentsOf: resourcesURL),
            styles: Data(contentsOf: stylesURL))
    }

    static func compile() throws -> CompiledStyleProject { try sources().compile() }

    /// The face the binding names, as a host reports it after hashing the file.
    static let verifiedFace = FontFaceIdentity(
        origin: .catalog, familyID: "source-sans-3", familyName: "Source Sans 3", faceID: "source-sans-3/regular",
        sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", faceIndex: 0)

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("petrol-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
