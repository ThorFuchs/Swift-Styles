#if canImport(SwiftUI)
import FontLibrary
import Foundation
import Observation
import ResourceDelivery

/// Font families an app doesn't contain and loads one at a time when the
/// person asks for them. A loaded family becomes ordinary faces of the
/// library.
///
/// The app supplies the list, such as the delivery index of a font package,
/// and the address of the files. Nothing is transferred before ``load(_:)``.
@MainActor
@Observable
public final class LoadableFontsModel {
    public enum State: Equatable, Sendable {
        case notLoaded
        case loading(ResourceProgress)
        case loaded
        case failed(String)
    }

    /// The offered families by name.
    public let packs: [ResourcePack]
    public let library: FontLibraryModel
    /// The name of the app's font service, shown as the faces' source.
    public let origin: String
    private let loader: ResourceLoader
    /// Why a family arrived but couldn't become faces of the library.
    private var importProblems: [String: String] = [:]

    /// The license status of the families that are offered.
    static let license = "SIL Open Font License 1.1"

    /// - Parameters:
    ///   - library: The library the families are loaded into.
    ///   - index: The families with sizes, licenses and digests. Only fonts
    ///     under the SIL Open Font License that the library can import are
    ///     offered.
    ///   - folder: Where the loaded files are kept.
    ///   - source: Where files come from, or `nil` while the app has no
    ///     address. Loaded families work without one.
    ///   - origin: The name of the app's font service. Keep it the same:
    ///     faces are recognized by it.
    public init(
        library: FontLibraryModel, index: ResourceIndex, folder: URL, source: (any ResourceSource)?, origin: String
    ) {
        self.library = library
        self.origin = origin
        packs = index.packs.filter(Self.isOffered)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        loader = ResourceLoader(index: index, store: ResourceStore(root: folder), source: source)
    }

    /// `false` while there is no address and no family is loaded. The font
    /// studio shows the section only when it can do something.
    public var isAvailable: Bool { loader.source != nil || !loader.directories.isEmpty }

    static func isOffered(_ pack: ResourcePack) -> Bool {
        let fonts = fontFiles(of: pack)
        return pack.license == "OFL-1.1" && !fonts.isEmpty
            && fonts.allSatisfy { file in
                let ext = (file.path as NSString).pathExtension.lowercased()
                return (ext == "ttf" || ext == "otf") && file.bytes <= FontAssetStore.maximumImportBytes
            }
    }

    nonisolated static func fontFiles(of pack: ResourcePack) -> [ResourceFile] {
        pack.files.filter { $0.role == "font" }
    }

    // MARK: State

    public func state(of pack: ResourcePack) -> State {
        if let problem = importProblems[pack.id] { return .failed(problem) }
        switch loader.state(of: pack.id) {
        case .loading(let progress): return .loading(progress)
        case .failed(let problem): return .failed(problem.message)
        case .installed:
            // Files whose faces the library doesn't have aren't usable yet.
            let known = Set(library.faces.map(\.assetSHA256))
            return Self.fontFiles(of: pack).allSatisfy { known.contains($0.sha256) } ? .loaded : .notLoaded
        case .notInstalled, nil: return .notLoaded
        }
    }

    /// Whether a face came from a loaded family, not from a file the person
    /// imported.
    public func isLoaded(_ face: FontFace) -> Bool { face.originalFileName.hasPrefix(prefix) }

    /// The loaded family a face came from.
    public func pack(for face: FontFace) -> ResourcePack? {
        guard isLoaded(face) else { return nil }
        return packs.first { pack in pack.files.contains { $0.sha256 == face.assetSHA256 } }
    }

    /// The faces of a family that can be shown.
    func faces(of pack: ResourcePack) -> [FontFace] {
        let digests = Set(Self.fontFiles(of: pack).map(\.sha256))
        return library.faces.filter { digests.contains($0.assetSHA256) }
    }

    /// The license as the family ships it, once it is loaded.
    public func licenseText(of pack: ResourcePack) -> String? {
        guard case .installed(let installed) = loader.state(of: pack.id) else { return nil }
        return pack.files.filter { $0.role == "notice" }.lazy
            .compactMap { try? String(contentsOf: installed.url(of: $0), encoding: .utf8) }
            .first { $0.localizedCaseInsensitiveContains("SIL Open Font License") }
    }

    // MARK: Actions

    /// Loads a family into the library. Call it only when the person asked
    /// for the family.
    public func load(_ pack: ResourcePack) async {
        importProblems[pack.id] = nil
        guard await loader.load(pack.id), case .installed(let installed) = loader.state(of: pack.id) else { return }
        do {
            try library.installFamily(
                files: Self.fontFiles(of: pack).map { installed.url(of: $0) },
                origin: "\(prefix)\(pack.title) · \(pack.version)", license: Self.license)
        } catch {
            try? await loader.remove(pack.id)
            importProblems[pack.id] = error.localizedDescription
        }
    }

    public func cancel(_ pack: ResourcePack) { loader.cancel(pack.id) }

    /// Removes a loaded family. A font of the same family that the person
    /// imported stays.
    public func remove(_ pack: ResourcePack) async throws {
        try library.removeFaces(faces(of: pack).filter(isLoaded))
        try await loader.remove(pack.id)
    }

    private var prefix: String { "\(origin) · " }
}

extension ResourcePack {
    var formattedSize: String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }

    var summary: String {
        let count = LoadableFontsModel.fontFiles(of: self).count
        return [group?.capitalized, "\(count) font file\(count == 1 ? "" : "s")", formattedSize, "OFL 1.1"]
            .compactMap(\.self).joined(separator: " · ")
    }
}
#endif
