// SPDX-License-Identifier: Apache-2.0
// Font Studio on a synthetic provider checkout: catalog states, verified faces only, explicit
// personal imports, one selection for all pickers, shared bytes and same-name conflicts.
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
@_spi(ResourceEvidence) import DocumentStyleTokens
import Foundation
import Testing

private struct Provider {
    let root: URL
    let projection: FontCatalogProjection
    let regular = Data("regular face bytes".utf8)
    let bold = Data("bold face bytes".utf8)

    init() throws {
        root = try Petrol.temporaryDirectory()
        let fonts = root.appendingPathComponent(FontCatalogProjection.fontsDirectory + "Demo")
        try FileManager.default.createDirectory(at: fonts, withIntermediateDirectories: true)
        try regular.write(to: fonts.appendingPathComponent("Demo-Regular.otf"))
        try Data("tampered".utf8).write(to: fonts.appendingPathComponent("Demo-Bold.otf"))
        let json: [String: Any] = [
            "schemaVersion": 1, "catalogRevision": "R1-TEST", "catalogSource": ["commit": "abc123"],
            "families": [
                ["familyID": "demo-sans", "selector": "sans.demo", "displayName": "Demo Sans", "category": "sans",
                 "state": "runtime", "runtime": ["license": "OFL-1.1", "faces": [
                    ["faceID": "demo-sans/regular", "path": "Demo/Demo-Regular.otf", "sha256": ResourceDigest.sha256(regular),
                     "faceIndex": 0, "weight": 400, "style": "upright"],
                    ["faceID": "demo-sans/bold", "path": "Demo/Demo-Bold.otf", "sha256": ResourceDigest.sha256(bold),
                     "faceIndex": 0, "weight": 700, "style": "upright"],
                    ["faceID": "demo-sans/italic", "path": "Demo/Demo-It.otf", "sha256": String(repeating: "0", count: 64),
                     "faceIndex": 0, "weight": 400, "style": "italic"],
                 ]]],
                ["familyID": "demo-serif", "selector": "serif.demo", "displayName": "Demo Serif", "category": "serif",
                 "state": "sourceOnly"],
                ["familyID": "demo-black", "selector": "blackletter.demo", "displayName": "Demo Black",
                 "category": "blackletter", "state": "catalogOnly"],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        try data.write(to: root.appendingPathComponent(FontCatalogProjection.file))
        projection = try FontCatalogProjection(data: data)
    }
}

@Test func discoverShowsEveryFamilyWithItsState() throws {
    let provider = try Provider()
    let studio = FontStudio(projection: provider.projection, revision: "abc123")
    #expect(studio.stateCounts == ["runtime": 1, "sourceOnly": 1, "catalogOnly": 1])
    #expect(studio.discover().map(\.state) == ["runtime", "sourceOnly", "catalogOnly"])
    #expect(studio.discover(query: "serif").map(\.familyID) == ["demo-serif"])
    #expect(studio.discover(category: "blackletter").first?.faceCount == 0)
    #expect(studio.discover(state: "runtime").first?.faceCount == 3)
}

@Test func useOffersOnlyFacesWithVerifiedBytes() throws {
    let provider = try Provider()
    let studio = FontStudio(projection: provider.projection, revision: "abc123")
    let (faces, refused) = studio.verifiedFaces(fontRoot: provider.root)
    #expect(faces.map(\.faceID) == ["demo-sans/regular"])
    #expect(faces[0].provenance == "https://github.com/ThorFuchs/Swift-Fonts@abc123" && faces[0].license == "OFL-1.1")
    #expect(refused["demo-sans/italic"] == "file missing")
    #expect(refused["demo-sans/bold"]?.hasPrefix("digest ") == true)
}

@Test func personalFacesNeedChoiceLicenseProvenanceAndMatchingBytes() throws {
    let bytes = Data("my font".utf8)
    let face = FontStudioFace(
        origin: .personal, familyID: "my-sans", familyName: "My Sans", faceID: "my-sans/regular", file: "my.otf",
        sha256: ResourceDigest.sha256(bytes), faceIndex: 0, weight: 400, style: "upright", license: "OFL-1.1",
        provenance: "imported my.otf")
    #expect(throws: FontStudio.Refusal.notChosen) { try FontStudio.admit(face, bytes: bytes, chosen: false) }
    var unlicensed = face
    unlicensed.license = " "
    #expect(throws: FontStudio.Refusal.missingLicense) { try FontStudio.admit(unlicensed, bytes: bytes, chosen: true) }
    var anonymous = face
    anonymous.provenance = ""
    #expect(throws: FontStudio.Refusal.missingProvenance) { try FontStudio.admit(anonymous, bytes: bytes, chosen: true) }
    #expect(throws: FontStudio.Refusal.self) { try FontStudio.admit(face, bytes: Data("other".utf8), chosen: true) }
    #expect(try FontStudio.admit(face, bytes: bytes, chosen: true) == face)
}

@Test func oneSelectionSharesBytesAndRefusesToGuessByName() throws {
    let provider = try Provider()
    let catalog = FontStudio(projection: provider.projection, revision: "abc123").verifiedFaces(fontRoot: provider.root).faces[0]
    var sameBytes = catalog
    sameBytes.origin = .personal
    sameBytes.provenance = "imported Demo-Regular.otf"
    var otherBytes = catalog
    otherBytes.origin = .download
    otherBytes.sha256 = String(repeating: "f", count: 64)
    otherBytes.provenance = "downloaded demo.zip"

    let selection = FontSelection(document: [catalog], session: [sameBytes])
    #expect(selection.entries.count == 1)
    #expect(selection.entries[0].provenances == [catalog.provenance, "imported Demo-Regular.otf"])
    #expect(selection.lookup(familyName: "Demo Sans", weight: 400, style: "upright") == .face(catalog))
    #expect(selection.lookup(familyName: "Demo Sans", weight: 700, style: "upright") == .missing)

    let clash = FontSelection(document: [catalog], session: [otherBytes])
    #expect(clash.conflicts.count == 1 && clash.conflicts[0].sha256.count == 2)
    guard case .ambiguous(let both) = clash.lookup(familyName: "Demo Sans", weight: 400, style: "upright") else {
        Issue.record("same name, different bytes must be ambiguous")
        return
    }
    #expect(both.count == 2)
}

@Test func sessionFacesEnterTheDocumentOnlyWhenAdopted() throws {
    let compiled = try Petrol.compile()
    let regular = Petrol.verifiedFace
    func face(_ identity: FontFaceIdentity, weight: Int, style: String) -> FontStudioFace {
        FontStudioFace(origin: .catalog, familyID: identity.familyID, familyName: identity.familyName,
                       faceID: identity.faceID, file: "", sha256: identity.sha256, faceIndex: identity.faceIndex,
                       weight: weight, style: style, license: "OFL-1.1", provenance: "provider")
    }
    let document = FontSelection(document: [face(regular, weight: 400, style: "upright")])
    #expect(document.missing(in: compiled) == ["sans.source.bold (source-sans-3/bold)", "sans.source.italic (source-sans-3/italic)"])
    let withSession = FontSelection(document: document.document, session: [
        face(Petrol.boldFace, weight: 700, style: "upright"), face(Petrol.italicFace, weight: 400, style: "italic")])
    #expect(withSession.missing(in: compiled).isEmpty)

    // Adopting a session face writes its binding; the draft can take it back.
    var draft = StyleProjectDraft(sources: try Petrol.sources())
    let demo = FontStudioFace(
        origin: .personal, familyID: "my-sans", familyName: "My Sans", faceID: "my-sans/regular", file: "my.otf",
        sha256: String(repeating: "a", count: 64), faceIndex: 0, weight: 400, style: "upright", license: "OFL-1.1",
        provenance: "imported my.otf")
    try draft.setFontBinding("sans.mine", demo.binding(provider: "personal", revision: "import-1", catalogRevision: nil,
                                                       generic: .sansSerif))
    #expect(draft.sources.resources["fonts"]?["sans.mine"]?["sha256"]?.stringValue == demo.sha256)
    try draft.sources.compile()
    try draft.undo()
    #expect(draft.sources == (try Petrol.sources()))
}

private func personalFace(_ family: String, file: String, bytes: String = "own font", weight: Int = 400) throws -> FontStudioFace {
    let data = Data(bytes.utf8)
    return try FontStudio.admit(FontStudioFace(
        origin: .personal, familyID: "own", familyName: family, faceID: "Own-\(weight)", file: file,
        sha256: ResourceDigest.sha256(data), faceIndex: 0, weight: weight, style: "normal", license: "OFL-1.1",
        provenance: "https://example.org"), bytes: data, chosen: true)
}

@Test func builtinStylesTakeAFontFileAndGiveItBack() throws {
    for theme in BuiltinThemes.all {
        var draft = StyleProjectDraft(sources: try StyleDocument(theme: theme).sources)
        let selectors = draft.sources.fontSelectors
        #expect(draft.sources.fontBindings.isEmpty && !selectors.isEmpty, "\(theme.name)")
        let original = draft.sources
        let face = try personalFace("Own Sans", file: "Own.ttf")
        // One file may serve every selector.
        for selector in selectors {
            #expect(draft.familyName(of: selector) != nil, "\(theme.name) \(selector)")
            try draft.bindFont(selector, to: face)
        }
        let compiled = try draft.sources.compile()
        #expect(compiled.boundFaces.map(\.binding.sha256) == [face.sha256])
        // The library of the style lists its fonts too. It must not bring the family names back.
        #expect(Set(compiled.theme.fonts.map(\.family)) == ["Own Sans"], "\(theme.name)")
        #expect(try compiled.css(mode: .light).source.contains("@font-face { font-family: 'Own Sans'; src: url('fonts/Own.ttf')"))
        for selector in selectors { try draft.removeFontBinding(selector) }
        #expect(draft.sources == original, "\(theme.name)")
        #expect(throws: StyleProjectError.tokenNotFound("font.unknown")) { try draft.bindFont("font.unknown", to: face) }
        #expect(throws: StyleProjectError.tokenNotFound("font.unknown")) { try draft.removeFontBinding("font.unknown") }
    }
}

@Test func aFaceKeepsItsOriginForASecondSelector() throws {
    let provider = try Provider()
    let studio = FontStudio(projection: provider.projection, revision: "abc123")
    let catalogFace = try #require(studio.verifiedFaces(fontRoot: provider.root).faces.first)
    var draft = StyleProjectDraft(sources: try StyleDocument(theme: BuiltinThemes.all[0]).sources)
    let selectors = draft.sources.fontSelectors
    try #require(selectors.count >= 2)
    try draft.bindFont(selectors[0], to: personalFace("Own Sans", file: "Own.ttf"))
    // The picker now lists the face from the style, not from the session.
    let listed = try #require(FontSelection(project: draft.sources, session: []).entries.first).face
    #expect(listed.origin == .personal)
    try draft.bindFont(selectors[1], to: listed, studio: studio)
    #expect(draft.sources.fontBindings[selectors[1]] == draft.sources.fontBindings[selectors[0]].map {
        var other = $0
        other.generic = draft.sources.fontFamilies[selectors[1]]!.generic
        return other
    })
    #expect(draft.sources.fontBindings[selectors[1]]?.provider == "local")

    try draft.bindFont(selectors[0], to: catalogFace, studio: studio)
    #expect(draft.sources.fontBindings[selectors[0]]?.revision == "abc123")
    // A newer catalog doesn't change where a bound file came from.
    let newer = FontStudio(projection: provider.projection, revision: "def456")
    try draft.bindFont(selectors[1], to: catalogFace, studio: newer)
    #expect(draft.sources.fontBindings[selectors[1]]?.revision == "abc123")
}

@Test func differentFilesOfOneFamilyAndWeightStayAnError() throws {
    var draft = StyleProjectDraft(sources: try StyleDocument(theme: BuiltinThemes.all[0]).sources)
    let selectors = draft.sources.fontSelectors
    try #require(selectors.count >= 2)
    try draft.bindFont(selectors[0], to: personalFace("Own Sans", file: "Own.ttf"))
    try draft.bindFont(selectors[1], to: personalFace("Own Sans", file: "Other.ttf", bytes: "another file"))
    #expect(throws: StyleCompileError.self) { try draft.sources.compile() }
}

@Test func namesWithSpecialCharactersStayInsideTheirCSSString() throws {
    var draft = StyleProjectDraft(sources: try StyleDocument(theme: BuiltinThemes.all[0]).sources)
    for selector in draft.sources.fontSelectors {
        try draft.bindFont(selector, to: personalFace("Bob's Hand", file: "Bob's <#1> 100%.ttf"))
    }
    let css = try draft.sources.compile().css(mode: .light).source
    #expect(css.contains(#"@font-face { font-family: 'Bob\27 s Hand'; src: url('fonts/Bob\27 s \3c %231> 100%25.ttf')"#))
    // The rules name the same family as the face.
    #expect(css.contains(#"font-family: 'Bob\27 s Hand', "#))
}
