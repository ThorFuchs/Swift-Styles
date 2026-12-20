import Foundation

// Resource evidence: which font faces an output actually used, next to
// `ResolvedTheme.styleIdentity`.
//
// This is a test model for issue #13. It sits behind the
// `@_spi(ResourceEvidence)` gate, so it is not part of the package's public
// contract and may change or move without notice. It does not touch
// `StyleTheme`, its stored JSON or `styleIdentity`.
//
// The model only describes resources. It loads no font bytes, opens no files
// and imports nothing but Foundation. An adapter in the host checks the files
// and reports what it found as a `FontAvailabilitySnapshot`.

/// Where a font face comes from.
@_spi(ResourceEvidence)
public enum FontResourceOrigin: String, Codable, Hashable, Sendable, CaseIterable {
    /// A curated catalog that the host ships or downloads.
    case catalog
    /// The user's personal library.
    case personal
    /// A face installed in the operating system.
    case system
    /// A face added for one session only. It never belongs to a document.
    case session
}

/// One face of one font file, identified by its bytes.
@_spi(ResourceEvidence)
public struct FontFaceIdentity: Codable, Hashable, Sendable {
    public var origin: FontResourceOrigin
    /// A stable ID of the family within its origin, such as `literata`.
    public var familyID: String
    /// The family name the face reports. Two faces can share it.
    public var familyName: String
    /// A stable ID of the face within its family, such as `regular`.
    public var faceID: String
    /// Lower-case hex SHA-256 of the font file.
    public var sha256: String
    /// The index of the face in a collection file; 0 for a single font.
    public var faceIndex: Int

    public init(
        origin: FontResourceOrigin, familyID: String, familyName: String, faceID: String, sha256: String,
        faceIndex: Int = 0
    ) {
        self.origin = origin
        self.familyID = familyID
        self.familyName = familyName
        self.faceID = faceID
        self.sha256 = sha256.lowercased()
        self.faceIndex = faceIndex
    }
}

/// A variation axis setting, such as `wght` 450.
@_spi(ResourceEvidence)
public struct FontAxisValue: Codable, Hashable, Sendable {
    public var tag: String
    public var value: Double

    public init(_ tag: String, _ value: Double) {
        self.tag = tag
        self.value = value
    }
}

/// An OpenType feature setting, such as `liga` 0 or `ss01` 1.
@_spi(ResourceEvidence)
public struct FontFeatureValue: Codable, Hashable, Sendable {
    public var tag: String
    public var value: Int

    public init(_ tag: String, _ value: Int = 1) {
        self.tag = tag
        self.value = value
    }
}

/// The face one use of a document asks for, such as the body text.
@_spi(ResourceEvidence)
public struct FontUseRequest: Codable, Hashable, Sendable {
    /// What the face is used for, such as the role `body` or `code`.
    public var use: String
    /// The family name from the theme.
    public var familyName: String
    /// A stable family ID, when the document pins one. Without it the
    /// family name has to identify exactly one face.
    public var familyID: String?
    public var faceID: String
    /// The font file the document pins, if any.
    public var sha256: String?
    public var generic: GenericFontFamily
    /// The size in points.
    public var size: Double
    public var axes: [FontAxisValue]
    public var features: [FontFeatureValue]
    /// Whether a strict export needs this face.
    public var required: Bool

    public init(
        use: String, familyName: String, familyID: String? = nil, faceID: String = "regular",
        sha256: String? = nil, generic: GenericFontFamily = .serif, size: Double, axes: [FontAxisValue] = [],
        features: [FontFeatureValue] = [], required: Bool = true
    ) {
        self.use = use
        self.familyName = familyName
        self.familyID = familyID
        self.faceID = faceID
        self.sha256 = sha256?.lowercased()
        self.generic = generic
        self.size = size
        self.axes = axes
        self.features = features
        self.required = required
    }

    /// One request for each role that has a font in the resolved theme, in
    /// the order of the roles given.
    public static func requests(
        for theme: ResolvedTheme, mode: ThemeMode, roles: [DocumentStyleRole], required: Bool = true
    ) -> [FontUseRequest] {
        let resolved = theme.mode(mode)
        let body = resolved.style(for: .body)
        return roles.compactMap { role in
            let style = resolved.style(for: role)
            guard let font = style.font ?? (role == .body ? nil : body.font) else { return nil }
            let size = (style.size ?? body.size ?? ThemeLength(17)).points
            return FontUseRequest(
                use: role.rawValue, familyName: font.family, generic: font.generic, size: size, required: required)
        }
    }
}

/// The faces an adapter verified, at one moment.
@_spi(ResourceEvidence)
public struct FontAvailabilitySnapshot: Hashable, Sendable {
    /// The catalog revision the adapter discovered. Discovery only: it is
    /// not part of any output key.
    public var catalogRevision: String
    public var faces: [FontFaceIdentity]

    public init(catalogRevision: String = "", faces: [FontFaceIdentity]) {
        self.catalogRevision = catalogRevision
        self.faces = faces
    }

    /// The snapshot with faces chosen for one session added. The original
    /// snapshot, and every document key built from it, stays the same.
    public func addingSessionFaces(_ added: [FontFaceIdentity]) -> FontAvailabilitySnapshot {
        var copy = self
        copy.faces += added.map { face in
            var face = face
            face.origin = .session
            return face
        }
        return copy
    }

    /// The distinct faces that match a request.
    func candidates(for request: FontUseRequest) -> [FontFaceIdentity] {
        var seen = Set<FontFaceIdentity>()
        return faces.filter { face in
            guard face.faceID == request.faceID else { return false }
            if let id = request.familyID, face.familyID != id { return false }
            if request.familyID == nil, face.familyName != request.familyName { return false }
            if let digest = request.sha256, face.sha256 != digest { return false }
            return seen.insert(face).inserted
        }
    }
}

/// Why a use couldn't be verified.
@_spi(ResourceEvidence)
public enum FontUnverifiableReason: String, Codable, Hashable, Sendable {
    /// No verified face matches, and no named substitute is allowed.
    case missing
    /// More than one face matches the request, such as two files with the
    /// same family name. None is chosen silently.
    case ambiguous
    /// The named substitute isn't available either.
    case substituteMissing
}

/// What a target actually used for one request.
@_spi(ResourceEvidence)
public enum FontBindingOutcome: Hashable, Sendable {
    /// The requested face, with the bytes that were loaded.
    case exact(FontFaceIdentity)
    /// A named preview substitute for a missing face, with a diagnostic.
    case substituted(FontFaceIdentity, diagnostic: String)
    /// Nothing that could be verified. Rendering must not fall back to a
    /// system font silently.
    case unverifiable(FontUnverifiableReason, candidates: [FontFaceIdentity])

    /// The face that renders the use, if any.
    public var effectiveFace: FontFaceIdentity? {
        switch self {
        case .exact(let face), .substituted(let face, _): face
        case .unverifiable: nil
        }
    }

    public var isExact: Bool {
        if case .exact = self { true } else { false }
    }
}

/// The effective binding of one use.
@_spi(ResourceEvidence)
public struct FontBindingEvidence: Hashable, Sendable {
    public let request: FontUseRequest
    public let outcome: FontBindingOutcome
}

/// Whether the output is a preview or a strict export.
@_spi(ResourceEvidence)
public enum ResourceEvidencePurpose: String, Codable, Hashable, Sendable {
    /// May use a named substitute, with a diagnostic.
    case preview
    /// Needs the exact face for every required use.
    case strictExport
}

/// Why a strict export stopped.
@_spi(ResourceEvidence)
public enum ResourceEvidenceError: Error, Equatable, Sendable {
    /// Required uses that weren't bound exactly, by use.
    case strictExportRefused([String: String])
}

/// The resource evidence of one output: the style identity and the
/// effective binding of every font use, with a digest that output caches
/// key by.
@_spi(ResourceEvidence)
public struct ResourceEvidence: Hashable, Sendable {
    /// The canonical format; part of the key.
    public static let formatVersion = 1

    public let styleIdentity: String
    /// A stable text of the document's changes.
    public let overrides: String
    public let mode: ThemeMode
    public let profileVersion: String
    public let rendererVersion: String
    public let purpose: ResourceEvidencePurpose
    /// In the order of the requests.
    public let bindings: [FontBindingEvidence]

    /// Binds every request against a snapshot. A preview may use the named
    /// substitute for a generic family; a strict export uses none.
    public init(
        theme: ResolvedTheme, mode: ThemeMode, profileVersion: String, rendererVersion: String,
        requests: [FontUseRequest], availability: FontAvailabilitySnapshot,
        purpose: ResourceEvidencePurpose, previewSubstitutes: [GenericFontFamily: FontFaceIdentity] = [:]
    ) {
        styleIdentity = theme.styleIdentity
        overrides = String(decoding: theme.overrides.canonicalData, as: UTF8.self)
        self.mode = mode
        self.profileVersion = profileVersion
        self.rendererVersion = rendererVersion
        self.purpose = purpose
        bindings = requests.map { request in
            let candidates = availability.candidates(for: request)
            if candidates.count == 1 {
                return FontBindingEvidence(request: request, outcome: .exact(candidates[0]))
            }
            if candidates.count > 1 {
                return FontBindingEvidence(
                    request: request, outcome: .unverifiable(.ambiguous, candidates: candidates))
            }
            guard purpose == .preview, let substitute = previewSubstitutes[request.generic] else {
                return FontBindingEvidence(request: request, outcome: .unverifiable(.missing, candidates: []))
            }
            guard availability.faces.contains(substitute) else {
                return FontBindingEvidence(
                    request: request, outcome: .unverifiable(.substituteMissing, candidates: []))
            }
            let diagnostic =
                "\(request.use): \(request.familyName) \(request.faceID) is missing; "
                + "previewing with \(substitute.familyName) \(substitute.faceID)"
            return FontBindingEvidence(request: request, outcome: .substituted(substitute, diagnostic: diagnostic))
        }
    }

    /// The preview diagnostics, one for each substituted or unverifiable use.
    public var diagnostics: [String] {
        bindings.compactMap { binding in
            switch binding.outcome {
            case .exact: nil
            case .substituted(_, let diagnostic): diagnostic
            case .unverifiable(let reason, _): "\(binding.request.use): \(reason.rawValue)"
            }
        }
    }

    /// The canonical text the key digests. A bound face counts by origin,
    /// IDs, digest and face index, not by its family name. The catalog
    /// revision and faces no use is bound to aren't part of it.
    public var canonicalText: String {
        var lines = [
            "resource-evidence/\(Self.formatVersion)",
            "style \(styleIdentity)",
            "overrides \(Self.field(overrides))",
            "mode \(mode.rawValue)",
            "profile \(Self.field(profileVersion))",
            "renderer \(Self.field(rendererVersion))",
        ]
        for binding in bindings.sorted(by: { $0.request.use < $1.request.use }) {
            let request = binding.request
            let axes = request.axes.sorted { $0.tag < $1.tag }.map { "\(Self.field($0.tag))=\($0.value)" }
            let features = request.features.sorted { $0.tag < $1.tag }.map { "\(Self.field($0.tag))=\($0.value)" }
            var line = [
                "use \(Self.field(request.use))",
                "size=\(request.size)",
                "axes=[\(axes.joined(separator: ","))]",
                "features=[\(features.joined(separator: ","))]",
            ]
            switch binding.outcome {
            case .exact(let face):
                line += ["exact", Self.describe(face)]
            case .substituted(let face, _):
                line += ["substituted", "requested=\(Self.field(request.familyName))/\(request.faceID)"]
                line += ["with", Self.describe(face)]
            case .unverifiable(let reason, let candidates):
                line += ["unverifiable", reason.rawValue] + candidates.map(Self.describe).sorted()
            }
            lines.append(line.joined(separator: " "))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The output key: a SHA-256 of `canonicalText`.
    public var key: String { SHA256Digest.hex(of: Data(canonicalText.utf8)) }

    /// Throws unless every required use is bound to its exact face.
    public func requireStrictExport() throws {
        var refused: [String: String] = [:]
        for binding in bindings where binding.request.required {
            switch binding.outcome {
            case .exact: break
            case .substituted: refused[binding.request.use] = "substituted"
            case .unverifiable(let reason, _): refused[binding.request.use] = reason.rawValue
            }
        }
        if purpose != .strictExport {
            // A preview's evidence never satisfies a strict export.
            refused["*"] = "preview"
        }
        guard refused.isEmpty else { throw ResourceEvidenceError.strictExportRefused(refused) }
    }

    /// Checks the evidence, then writes. Nothing is written when a required
    /// face is missing, ambiguous or substituted.
    public func writeStrictExport<Result>(_ write: () throws -> Result) throws -> Result {
        try requireStrictExport()
        return try write()
    }

    private static func describe(_ face: FontFaceIdentity) -> String {
        "\(face.origin.rawValue):\(field(face.familyID))/\(field(face.faceID))"
            + "@\(face.sha256)#\(face.faceIndex)"
    }

    /// Percent-escapes characters that separate fields.
    private static func field(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// An output cache that rechecks availability before every hit: the key is
/// computed from a fresh snapshot, so a hit means the same faces are bound.
@_spi(ResourceEvidence)
public struct ResourceEvidenceCache<Value: Sendable>: Sendable {
    private var entries: [String: Value] = [:]

    public init() {}

    public var count: Int { entries.count }

    /// The cached output for evidence built from a fresh snapshot.
    public func value(for evidence: ResourceEvidence) -> Value? { entries[evidence.key] }

    public mutating func store(_ value: Value, for evidence: ResourceEvidence) { entries[evidence.key] = value }
}
