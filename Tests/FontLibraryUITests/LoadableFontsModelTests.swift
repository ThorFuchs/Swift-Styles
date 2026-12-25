#if os(macOS)
import FontLibrary
import Foundation
import ResourceDelivery
import Testing

@testable import FontLibraryUI

/// Loading families without a network. A fake reader stands in for Core Text.
@MainActor
@Suite("Loadable fonts")
struct LoadableFontsModelTests {
    private struct MemorySource: ResourceSource {
        let files: [String: Data]
        func data(for file: ResourceFile) async throws -> Data {
            guard let data = files[file.sha256] else { throw ResourceSourceError.notFound(file.path) }
            return data
        }
    }

    @MainActor
    private struct Setup {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LoadableFonts-\(UUID().uuidString)")
        let font: Data
        let notice = Data("SIL Open Font License 1.1".utf8)
        let library: FontLibraryModel

        init(font: Data = Data([0, 1, 0, 0]) + Data(repeating: 0, count: 12) + Data("Demo-Regular".utf8)) {
            self.font = font
            library = FontLibraryModel(
                index: FontLibraryIndex(store: FontAssetStore(root: folder.appendingPathComponent("Library"))),
                keychainService: "org.example.tests.unused", catalogCache: nil,
                reader: { data in
                    data.suffix(12) == Data("Demo-Regular".utf8)
                        ? [FontFaceName(postScriptName: "Demo-Regular", familyName: "Demo", styleName: "Regular")] : nil
                })
        }

        func cleanUp() { try? FileManager.default.removeItem(at: folder) }

        func pack(_ id: String = "demo", license: String = "OFL-1.1", path: String = "Demo.ttf") -> ResourcePack {
            ResourcePack(
                id: id, title: "Demo", group: "sans", version: "1", license: license,
                files: [
                    ResourceFile(path: path, sha256: ResourceDigest.sha256(font), bytes: font.count, role: "font"),
                    ResourceFile(
                        path: "OFL.txt", sha256: ResourceDigest.sha256(notice), bytes: notice.count, role: "notice"),
                ])
        }

        func model(packs: [ResourcePack]? = nil, online: Bool = true, empty: Bool = false) throws -> LoadableFontsModel {
            let files = empty ? [:] : [ResourceDigest.sha256(font): font, ResourceDigest.sha256(notice): notice]
            return LoadableFontsModel(
                library: library, index: try ResourceIndex(provider: "demo", packs: packs ?? [pack()]),
                folder: folder.appendingPathComponent("Loaded"), source: online ? MemorySource(files: files) : nil,
                origin: "Example Fonts")
        }
    }

    @Test func loadsAndRemovesAFamily() async throws {
        let setup = Setup()
        defer { setup.cleanUp() }
        let model = try setup.model()
        let pack = model.packs[0]
        #expect(model.isAvailable && model.state(of: pack) == .notLoaded)

        await model.load(pack)
        let face = try #require(setup.library.faces.first)
        #expect(model.state(of: pack) == .loaded)
        #expect(face.licenseStatus == "SIL Open Font License 1.1" && face.originalFileName == "Example Fonts · Demo · 1")
        #expect(model.pack(for: face)?.id == pack.id && model.licenseText(of: pack) != nil)

        // A loaded family needs no address.
        let offline = try setup.model(online: false)
        #expect(offline.isAvailable && offline.state(of: pack) == .loaded)

        let collection = try #require(setup.library.createCollection(named: "Books"))
        setup.library.add([face], toCollection: collection.id)
        setup.library.setFavorite(true, for: [face])
        try await model.remove(pack)
        #expect(setup.library.faces.isEmpty && model.state(of: pack) == .notLoaded)
        #expect(setup.library.organization.collections.map(\.faceIDs) == [[]])
        #expect(!setup.library.isFavorite([face]))
        #expect(try !setup.model(online: false).isAvailable)
    }

    @Test func aFontThePersonImportedStaysTheirs() async throws {
        let setup = Setup()
        defer { setup.cleanUp() }
        try FileManager.default.createDirectory(at: setup.folder, withIntermediateDirectories: true)
        let own = setup.folder.appendingPathComponent("Own.ttf")
        try setup.font.write(to: own)
        #expect(setup.library.importFiles([own]).count == 1)
        let model = try setup.model()
        await model.load(model.packs[0])
        #expect(model.state(of: model.packs[0]) == .loaded)
        try await model.remove(model.packs[0])
        #expect(setup.library.faces.map(\.originalFileName) == ["Own.ttf"])
        #expect(setup.library.fontData == [setup.font])
    }

    @Test func aFailedLoadLeavesNothingBehind() async throws {
        let setup = Setup()
        defer { setup.cleanUp() }
        let missing = try setup.model(empty: true)
        await missing.load(missing.packs[0])
        guard case .failed(let message) = missing.state(of: missing.packs[0]) else {
            Issue.record("A missing file must be reported")
            return
        }
        #expect(!message.isEmpty && setup.library.faces.isEmpty)

        let broken = Setup(font: Data("not a font at all".utf8))
        defer { broken.cleanUp() }
        let model = try broken.model()
        await model.load(model.packs[0])
        #expect(model.state(of: model.packs[0]) == .failed(FontImportError.invalidFont.localizedDescription))
        #expect(broken.library.faces.isEmpty)
        #expect(try !broken.model(online: false).isAvailable)
    }

    @Test func offersOnlyOpenFontsThatCanBeImported() throws {
        let setup = Setup()
        defer { setup.cleanUp() }
        let model = try setup.model(packs: [
            setup.pack(), setup.pack("other-license", license: "Apache-2.0"), setup.pack("collection", path: "Demo.ttc"),
        ])
        #expect(model.packs.map(\.id) == ["demo"])
    }
}
#endif
