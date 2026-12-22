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
    static let boldFace = FontFaceIdentity(
        origin: .catalog, familyID: "source-sans-3", familyName: "Source Sans 3", faceID: "source-sans-3/bold",
        sha256: "7776ddb9f3eb58683e59f28d558d8896b768c2d0c80799fb3f1c56c54dfd98c9", faceIndex: 0)
    static let italicFace = FontFaceIdentity(
        origin: .catalog, familyID: "source-sans-3", familyName: "Source Sans 3", faceID: "source-sans-3/italic",
        sha256: "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462", faceIndex: 0)
    /// Every face the Petrol roles use: Regular for 400, Bold for 700, Italic for emphasis.
    static let verifiedFaces = [verifiedFace, boldFace, italicFace]

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("petrol-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
