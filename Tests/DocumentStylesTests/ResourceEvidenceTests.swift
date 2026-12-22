@_spi(ResourceEvidence) import DocumentStyles
import Foundation
import Testing

// Every face here is a deterministic synthetic identity: the digests are
// made-up hex strings and no font file is loaded. These tests check the
// shape of the evidence and the key, not an actual load.

private func digest(_ seed: Character) -> String { String(repeating: seed, count: 64) }

private func literata(_ seed: Character = "a", faceIndex: Int = 0, origin: FontResourceOrigin = .catalog)
    -> FontFaceIdentity
{
    FontFaceIdentity(
        origin: origin, familyID: "literata", familyName: "Literata", faceID: "regular", sha256: digest(seed),
        faceIndex: faceIndex)
}

private let jetBrainsMono = FontFaceIdentity(
    origin: .catalog, familyID: "jetbrains-mono", familyName: "JetBrains Mono", faceID: "regular",
    sha256: digest("c"))
private let systemSerif = FontFaceIdentity(
    origin: .system, familyID: "system-serif", familyName: "Times", faceID: "regular", sha256: digest("d"))
private let systemMono = FontFaceIdentity(
    origin: .system, familyID: "system-mono", familyName: "Menlo", faceID: "regular", sha256: digest("e"))
private let unusedFamily = FontFaceIdentity(
    origin: .catalog, familyID: "inter", familyName: "Inter", faceID: "regular", sha256: digest("f"))

private let substitutes: [GenericFontFamily: FontFaceIdentity] = [.serif: systemSerif, .monospace: systemMono]

/// A tiny theme with a body and a code role.
private func makeStyleTheme(name: String = "Evidence", body: String = "Literata", code: String = "JetBrains Mono")
    -> StyleTheme
{
    StyleTheme(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000E0001")!,
        name: name,
        fonts: [
            ThemeFont(id: "font/body", label: "Body", family: body, fallback: .serif),
            ThemeFont(id: "font/code", label: "Code", family: code, fallback: .monospace),
        ],
        colors: [
            ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#101010"),
            ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
        ],
        surfaces: [],
        scales: [ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16)],
        styles: [
            ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
            ThemeRoleStyle(role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ThemeRoleStyle(role: .code, fontRef: "font/code"),
        ])
}

private func makeTheme(
    name: String = "Evidence", body: String = "Literata", code: String = "JetBrains Mono",
    overrides: DocumentStyleOverrides = .init()
) throws -> ResolvedTheme {
    try ResolvedTheme(makeStyleTheme(name: name, body: body, code: code), overrides: overrides)
}

private func evidence(
    _ theme: ResolvedTheme, _ availability: FontAvailabilitySnapshot, mode: ThemeMode = .light,
    purpose: ResourceEvidencePurpose = .preview, requests: [FontUseRequest]? = nil
) -> ResourceEvidence {
    ResourceEvidence(
        theme: theme, mode: mode, profileVersion: "profile-1", rendererVersion: "renderer-1",
        requests: requests ?? FontUseRequest.requests(for: theme, mode: mode, roles: [.body, .code]),
        availability: availability, purpose: purpose, previewSubstitutes: substitutes)
}

private func snapshot(_ faces: [FontFaceIdentity], revision: String = "r1") -> FontAvailabilitySnapshot {
    FontAvailabilitySnapshot(catalogRevision: revision, faces: faces + [systemSerif, systemMono])
}

@Suite("Resource evidence")
struct ResourceEvidenceTests {
    @Test func requestsComeFromTheResolvedTheme() throws {
        let requests = FontUseRequest.requests(for: try makeTheme(), mode: .light, roles: [.body, .code])
        #expect(requests.map(\.use) == [DocumentStyleRole.body.rawValue, DocumentStyleRole.code.rawValue])
        #expect(requests.map(\.familyName) == ["Literata", "JetBrains Mono"])
        #expect(requests.map(\.generic) == [.serif, .monospace])
        #expect(requests[0].size == 12)
    }

    @Test func styleIdentityAloneDoesNotSeeTheFontBytes() throws {
        let theme = try makeTheme()
        let a = evidence(theme, snapshot([literata("a"), jetBrainsMono]))
        let b = evidence(theme, snapshot([literata("b"), jetBrainsMono]))
        #expect(a.styleIdentity == b.styleIdentity)
        #expect(a.key != b.key)
    }

    // 1
    @Test func sameFamilyNameWithOtherBytesChangesTheKey() throws {
        let theme = try makeTheme()
        let a = evidence(theme, snapshot([literata("a"), jetBrainsMono]))
        let b = evidence(theme, snapshot([literata("b"), jetBrainsMono]))
        #expect(a.bindings[0].outcome == .exact(literata("a")))
        #expect(b.bindings[0].outcome == .exact(literata("b")))
        #expect(a.key != b.key)
    }

    // 2
    @Test func sameBytesWithOtherFaceIndexChangesTheKey() throws {
        let theme = try makeTheme()
        let a = evidence(theme, snapshot([literata("a", faceIndex: 0), jetBrainsMono]))
        let b = evidence(theme, snapshot([literata("a", faceIndex: 1), jetBrainsMono]))
        #expect(a.key != b.key)
    }

    @Test func sizeAxesFeaturesModeAndVersionsChangeTheKey() throws {
        let theme = try makeTheme()
        let faces = snapshot([literata(), jetBrainsMono])
        func key(
            size: Double = 12, axes: [FontAxisValue] = [], features: [FontFeatureValue] = [],
            mode: ThemeMode = .light, renderer: String = "renderer-1", profile: String = "profile-1"
        ) -> String {
            ResourceEvidence(
                theme: theme, mode: mode, profileVersion: profile, rendererVersion: renderer,
                requests: [
                    FontUseRequest(use: "body", familyName: "Literata", size: size, axes: axes, features: features)
                ],
                availability: faces, purpose: .preview
            ).key
        }
        let base = key()
        #expect(key(size: 13) != base)
        #expect(key(axes: [FontAxisValue("wght", 450)]) != base)
        #expect(key(features: [FontFeatureValue("liga", 0)]) != base)
        #expect(key(mode: .dark) != base)
        #expect(key(renderer: "renderer-2") != base)
        #expect(key(profile: "profile-2") != base)
        // Order of axes and features doesn't matter.
        #expect(
            key(axes: [FontAxisValue("wght", 450), FontAxisValue("opsz", 14)])
                == key(axes: [FontAxisValue("opsz", 14), FontAxisValue("wght", 450)]))
    }

    @Test func overridesChangeTheKey() throws {
        let theme = try makeTheme()
        let changed = try makeTheme(
            overrides: DocumentStyleOverrides(colors: ["color/ink": .init(light: "#222222", dark: "#DDDDDD")]))
        let faces = snapshot([literata(), jetBrainsMono])
        let a = evidence(theme, faces)
        let b = evidence(changed, faces)
        #expect(a.overrides != b.overrides)
        #expect(a.key != b.key)
    }

    @Test func sameNameCollisionIsUnverifiableNotChosen() throws {
        let theme = try makeTheme()
        let personal = literata("b", origin: .personal)
        let result = evidence(theme, snapshot([literata("a"), personal, jetBrainsMono]))
        guard case .unverifiable(.ambiguous, let candidates) = result.bindings[0].outcome else {
            Issue.record("expected an ambiguous binding, got \(result.bindings[0].outcome)")
            return
        }
        #expect(Set(candidates) == [literata("a"), personal])
        #expect(result.bindings[0].outcome.effectiveFace == nil)
        // A pinned digest resolves the collision.
        var pinned = FontUseRequest.requests(for: theme, mode: .light, roles: [.body, .code])
        pinned[0].sha256 = personal.sha256
        let resolved = evidence(theme, snapshot([literata("a"), personal, jetBrainsMono]), requests: pinned)
        #expect(resolved.bindings[0].outcome == .exact(personal))
    }

    // 3
    @Test func missingFaceUsesANamedPreviewSubstituteAndStrictExportRefuses() throws {
        let theme = try makeTheme()
        let preview = evidence(theme, snapshot([jetBrainsMono]))
        guard case .substituted(let face, let diagnostic) = preview.bindings[0].outcome else {
            Issue.record("expected a substitute, got \(preview.bindings[0].outcome)")
            return
        }
        #expect(face == systemSerif)
        #expect(diagnostic.contains("Literata"))
        #expect(preview.diagnostics == [diagnostic])
        #expect(preview.canonicalText.contains("substituted requested=Literata/regular with system:system-serif"))
        #expect(throws: ResourceEvidenceError.strictExportRefused(["body": "substituted", "*": "preview"])) {
            try preview.requireStrictExport()
        }
        let strict = evidence(theme, snapshot([jetBrainsMono]), purpose: .strictExport)
        #expect(strict.bindings[0].outcome == .unverifiable(.missing, candidates: []))
        #expect(throws: ResourceEvidenceError.strictExportRefused(["body": "missing"])) {
            try strict.requireStrictExport()
        }
    }

    @Test func noSilentSystemFallbackWithoutANamedSubstitute() throws {
        let theme = try makeTheme()
        let result = ResourceEvidence(
            theme: theme, mode: .light, profileVersion: "p", rendererVersion: "r",
            requests: FontUseRequest.requests(for: theme, mode: .light, roles: [.body]),
            availability: snapshot([]), purpose: .preview)
        #expect(result.bindings[0].outcome == .unverifiable(.missing, candidates: []))
        #expect(result.diagnostics == ["body: missing"])
    }

    // 4
    @Test func originalBecomingAvailableReplacesTheSubstitute() throws {
        let theme = try makeTheme()
        var cache = ResourceEvidenceCache<String>()
        let before = evidence(theme, snapshot([jetBrainsMono]))
        cache.store("preview rendering", for: before)
        #expect(before.bindings[0].outcome.isExact == false)

        // The adapter's fresh snapshot now has Literata.
        let after = evidence(theme, snapshot([literata(), jetBrainsMono]))
        #expect(after.bindings[0].outcome == .exact(literata()))
        #expect(after.key != before.key)
        #expect(cache.value(for: after) == nil)
        #expect(after.canonicalText.contains("substituted") == false)
        try evidence(theme, snapshot([literata(), jetBrainsMono]), purpose: .strictExport).requireStrictExport()
    }

    // 5
    @Test func catalogChangeForAnUnusedFamilyKeepsTheKey() throws {
        let theme = try makeTheme()
        var cache = ResourceEvidenceCache<String>()
        let before = evidence(theme, snapshot([literata(), jetBrainsMono], revision: "r1"))
        cache.store("rendering", for: before)
        let after = evidence(theme, snapshot([literata(), jetBrainsMono, unusedFamily], revision: "r2"))
        #expect(after.key == before.key)
        #expect(cache.value(for: after) == "rendering")
        // Changing a used face doesn't hit.
        let changed = evidence(theme, snapshot([literata("b"), jetBrainsMono, unusedFamily], revision: "r3"))
        #expect(cache.value(for: changed) == nil)
    }

    // 6
    @Test func twoDocumentsHaveIndependentEvidence() throws {
        let first = try makeTheme(name: "First")
        let second = try makeTheme(name: "Second", body: "Inter")
        let interRequests = [FontUseRequest(use: "body", familyName: "Inter", generic: .sansSerif, size: 12)]
        let base = snapshot([literata(), jetBrainsMono, unusedFamily])
        let firstKey = evidence(first, base).key
        let secondKey = evidence(second, base, requests: interRequests).key
        #expect(firstKey != secondKey)

        // A new Literata file changes only the first document.
        let updated = snapshot([literata("b"), jetBrainsMono, unusedFamily])
        #expect(evidence(first, updated).key != firstKey)
        #expect(evidence(second, updated, requests: interRequests).key == secondKey)
    }

    // 7
    @Test func sessionSelectionStaysInItsSession() throws {
        let theme = try makeTheme()
        let persistent = snapshot([jetBrainsMono])
        let documentKey = evidence(theme, persistent).key

        // Session A adds Literata for itself only.
        let sessionA = persistent.addingSessionFaces([literata("b", origin: .personal)])
        let inSessionA = evidence(theme, sessionA)
        #expect(inSessionA.bindings[0].outcome.effectiveFace?.origin == .session)
        #expect(inSessionA.key != documentKey)

        // The document's persistent evidence and session B are unchanged.
        #expect(evidence(theme, persistent).key == documentKey)
        let sessionB = persistent.addingSessionFaces([])
        #expect(evidence(theme, sessionB).key == documentKey)
        #expect(persistent.faces.contains { $0.origin == .session } == false)
    }

    // 8
    @Test func strictExportStopsBeforeWriting() throws {
        let theme = try makeTheme()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("evidence-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: output) }
        let strict = evidence(theme, snapshot([jetBrainsMono]), purpose: .strictExport)
        var wrote = false
        #expect(throws: ResourceEvidenceError.self) {
            try strict.writeStrictExport {
                wrote = true
                try Data("pdf".utf8).write(to: output)
            }
        }
        #expect(wrote == false)
        #expect(FileManager.default.fileExists(atPath: output.path) == false)

        // With every face exact, the export writes.
        let complete = evidence(theme, snapshot([literata(), jetBrainsMono]), purpose: .strictExport)
        try complete.writeStrictExport { try Data("pdf".utf8).write(to: output) }
        #expect(FileManager.default.fileExists(atPath: output.path))
    }

    @Test func optionalUsesDoNotBlockStrictExport() throws {
        let theme = try makeTheme()
        var requests = FontUseRequest.requests(for: theme, mode: .light, roles: [.body, .code])
        requests[1].required = false
        let result = evidence(theme, snapshot([literata()]), purpose: .strictExport, requests: requests)
        #expect(result.bindings[1].outcome == .unverifiable(.missing, candidates: []))
        try result.requireStrictExport()
    }

    @Test func canonicalTextIsStable() throws {
        let theme = try makeTheme()
        let result = evidence(theme, snapshot([literata(), jetBrainsMono]))
        let lines = result.canonicalText.split(separator: "\n")
        #expect(lines.first == "resource-evidence/1")
        #expect(lines.contains("mode Light"))
        #expect(
            lines.contains(
                "use body size=12.0 axes=[] features=[] exact catalog:literata/regular@\(digest("a"))#0"))
        #expect(result.key == evidence(theme, snapshot([jetBrainsMono, literata()])).key)
        #expect(result.key.count == 64)
    }
}
