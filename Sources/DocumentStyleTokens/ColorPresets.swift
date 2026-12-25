// SPDX-License-Identifier: Apache-2.0
// Swift-Color's bundled palettes, gradients and meshes as values an editor can start from.
import ColorKit
import Foundation
import Paint

public struct ColorPresets: Sendable {
    public struct Palette: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var swatches: [StudioSwatch]
    }

    public struct Gradient: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var gradient: StudioGradient
    }

    public struct Mesh: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
    }

    public let palettes: [Palette]
    /// The linear and radial presets.
    public let gradients: [Gradient]
    public let meshes: [Mesh]
    private let paints: PaintPresets
    private let colors: ColorCatalog
    private let catalog: PaletteCatalog

    /// Read once from the resources of Swift-Color; `nil` when they are missing.
    public static let bundled: ColorPresets? = try? ColorPresets()

    init() throws {
        paints = try PaintPresets.bundled()
        colors = try ColorCatalog.bundled()
        catalog = try PaletteCatalog.bundled()
        let colors = colors
        palettes = try catalog.palettes.map { Palette(id: $0.id, title: $0.title, swatches: try $0.swatches(in: colors)) }
        gradients = paints.gradients.compactMap { preset in
            StudioGradient(preset).map { Gradient(id: preset.id, title: preset.id.capitalized, gradient: $0) }
        }
        meshes = paints.meshes.map { Mesh(id: $0.id, title: $0.id.split(separator: "-").map(\.capitalized).joined(separator: " ")) }
    }

    /// A bundled mesh on a page of this color.
    public func mesh(_ id: String, page: String) throws -> StudioMesh {
        try StudioMesh(preset: paints.mesh(id), page: page, catalog: colors)
    }

    /// A generated mesh with the colors of a bundled palette. The same seed, which isn't 0, gives the same mesh.
    public func mesh(seed: UInt32, palette id: String, page: String) throws -> StudioMesh {
        try StudioMesh(seed: seed, palette: catalog.palette(id), page: page, presets: paints, catalog: colors)
    }
}
