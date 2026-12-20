import Foundation
import Testing

@testable import FontLibrary

#if canImport(CoreText)
import CoreText
#endif

struct FontDetailTests {
    @Test func blockParserHandlesCommentsAndRanges() {
        let input = """
            # Blocks-18.0.0.txt
            0000..007F; Basic Latin
            2000..206F; General Punctuation # comment
            D800..DB7F; High Surrogates
            invalid row
            """
        let blocks = FontUnicodeBlocks.parse(input)
        #expect(blocks.count == 3)
        #expect(blocks[0].name == "Basic Latin")
        #expect(blocks[0].contains(65))
        #expect(!blocks[0].contains(0x2014))
        #expect(blocks[1].contains(0x2014))
        #expect(blocks[1].name == "General Punctuation")
        #expect(!blocks[2].contains(0x2014))
    }

    @Test func unicodeNamesAndCategories() {
        #expect(FontUnicodeBlocks.version == "18.0.0")
        #expect(FontUnicodeBlocks.scalarName(0x2014) == "EM DASH")
        #expect(FontUnicodeBlocks.generalCategory(0x2014) == "dashPunctuation")
        #expect(FontUnicodeBlocks.scalarName(0x41) == "LATIN CAPITAL LETTER A")
        #expect(FontUnicodeBlocks.scalarName(0xD800) == nil)
        #expect(FontUnicodeBlocks.generalCategory(0x110000) == nil)
    }

    @Test func theBlockFileShipsWithThePackage() {
        #expect(FontUnicodeBlocks.all.count > 300)
        #expect(FontUnicodeBlocks.block(for: 0x2014) == "General Punctuation")
        #expect(FontUnicodeBlocks.block(for: 0x41) == "Basic Latin")
        #expect(FontUnicodeBlocks.block(for: 0x10FFFF) != "Basic Latin")
    }

    @Test func libraryFacesPointToTheirExactAsset() {
        let store = FontAssetStore(root: URL(fileURLWithPath: "/tmp/FontLibraryTests-lookup"))
        let face = FontFace(
            id: "digest:Literata-Regular", familyName: "Literata", postScriptName: "Literata-Regular",
            styleName: "Regular", assetSHA256: String(repeating: "a", count: 64),
            assetFileName: String(repeating: "a", count: 64) + ".ttf", byteCount: 123,
            originalFileName: "literata.ttf")
        defer { try? FileManager.default.removeItem(at: store.root) }
        let result = FontDetailFace.libraryFaces(family: "Literata", in: [face], store: store)
        #expect(result.count == 1)
        #expect(result[0].id == face.id)
        #expect(result[0].sha256 == face.assetSHA256)
        #expect(result[0].localURL?.lastPathComponent == face.assetFileName)
        #expect(FontDetailFace.libraryFaces(family: "Other", in: [face], store: store).isEmpty)
    }

    @Test func aMissingLibraryFileNeverFallsBackToTheSystem() async {
        let face = FontDetailFace(
            id: "missing", family: "Not Installed", postScriptName: "Missing-Regular", style: "Regular",
            localURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).otf"),
            sha256: String(repeating: "f", count: 64))
        await #expect(throws: FontDetailAnalysisFailure.missingFont) { try await FontDetailAnalyzer.analyze(face) }
    }

    @Test func aChangedLibraryFileIsRejectedBeforeParsing() async throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ttf")
        try Data("not a font file".utf8).write(to: location)
        defer { try? FileManager.default.removeItem(at: location) }
        let face = FontDetailFace(
            id: "tampered", family: "Tampered", postScriptName: "Tampered-Regular", style: "Regular",
            localURL: location, sha256: String(repeating: "0", count: 64))
        await #expect(throws: FontDetailAnalysisFailure.invalidAssetDigest) {
            try await FontDetailAnalyzer.analyze(face)
        }
    }

    #if canImport(CoreText)
    @Test func aSystemFontHasCoverageAndMetrics() async throws {
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        let name = CTFontCopyPostScriptName(font) as String
        // Only where the system actually has Helvetica.
        guard name == "Helvetica" else { return }
        let analysis = try await FontDetailAnalyzer.analyze(
            FontDetailFace(
                id: "system:Helvetica", family: "Helvetica", postScriptName: name, style: "Regular",
                localURL: nil, sha256: nil))
        #expect(analysis.encodedScalarCount > 40)
        #expect(analysis.totalGlyphCount > 40)
        #expect(analysis.coveredScalars == analysis.coveredScalars.sorted())
        #expect(analysis.glyphID(for: 65) != nil)
        #expect(analysis.unitsPerEm > 0)
        #expect(analysis.xHeight > 0)
    }
    #endif
}
