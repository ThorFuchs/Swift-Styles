// SPDX-License-Identifier: Apache-2.0
// A portable record of what a compiled style project resolved to: per mode, each assigned
// role with its values in theme, CSS and Typst units and their sources, and each resource
// as requested and as resolved. What a renderer actually loaded is a third stage that only
// the renderer can report; it is compared against this record, never inferred from it.
import ColorKit
import DesignTokensCore
@_spi(ResourceEvidence) import DocumentStyles
import Foundation
import Paint

extension CompiledStyleProject {
    /// The protocol as sorted-key JSON. `availability` is what the host verified (file digests),
    /// `renderer` names the target build the keys are for.
    @_spi(ResourceEvidence)
    public func protocolJSON(availability: FontAvailabilitySnapshot, purpose: ResourceEvidencePurpose,
                             renderer: String = "swift-styles/css+typst") throws -> Data {
        var modes: [String: JSONValue] = [:]
        for mode in ThemeMode.allCases {
            let resolvedMode = resolved.mode(mode)
            var roleEntries: [JSONValue] = []
            for role in roles {
                let documentRole = DocumentStyleRole(rawValue: role.role)!
                let style = resolvedMode.style(for: documentRole)
                var values: [String: JSONValue] = [:]
                if let size = style.size { values["size"] = length(size) }
                if let leading = style.layout.leading { values["lineHeight"] = .number(leading) }
                if let after = style.layout.after { values["spaceAfter"] = length(after) }
                if let before = style.layout.before { values["spaceBefore"] = length(before) }
                let box = style.box
                if let padding = box.paddingBlock { values["paddingBlock"] = length(padding) }
                if let padding = box.paddingInline { values["paddingInline"] = length(padding) }
                if let radius = box.radius { values["radius"] = length(radius) }
                for (name, border) in [
                    ("borderTop", box.borderTop), ("borderEnd", box.borderEnd), ("borderBottom", box.borderBottom),
                    ("borderStart", box.borderStart),
                ] {
                    switch border {
                    case .line(let width, let color, let style)?:
                        values[name] = .object([
                            "width": length(width), "color": .string(color.hex), "style": .string(style.rawValue),
                        ])
                    case .zero?: values[name] = .string("none")
                    case nil: break
                    }
                }
                if let font = style.font { values["fontFamily"] = .string(font.family) }
                if let weight = style.text.weight { values["weight"] = .string(weight.rawValue) }
                if let color = style.foreground { values["foreground"] = .string(color.hex) }
                switch style.surface {
                case .solid(let fill)?: values["surfaceColor"] = .string(fill.hex)
                case .linear(let a, let b, _)?: values["surfaceColor"] = .string("\(a.hex)→\(b.hex)")
                case nil: break
                }
                if let tile = tiles.first(where: { $0.role == documentRole }) {
                    values["surfacePaint"] = .string("\(tile.pattern.id) \(tile.pattern.key)")
                }
                roleEntries.append(.object([
                    "role": .string(role.role),
                    "styles": .array(role.chain.map(JSONValue.string)),
                    "sources": .object(role.properties.mapValues {
                        .object(["style": .string($0.style), "source": .string($0.source)])
                    }),
                    "values": .object(values),
                ]))
            }
            let evidence = ResourceEvidence(
                theme: resolved, mode: mode, profileVersion: profile, rendererVersion: renderer,
                requests: fontRequests(mode: mode), availability: availability, purpose: purpose)
            var fontEntries: [JSONValue] = []
            for (use, binding) in zip(faces, evidence.bindings) {
                var outcome: [String: JSONValue] = [:]
                switch binding.outcome {
                case .exact(let face):
                    outcome = ["state": .string("exact"), "sha256": .string(face.sha256), "faceIndex": .number(Double(face.faceIndex)),
                               "origin": .string(face.origin.rawValue)]
                case .substituted(let face, let diagnostic):
                    outcome = ["state": .string("substituted"), "sha256": .string(face.sha256), "diagnostic": .string(diagnostic)]
                case .unverifiable(let reason, let candidates):
                    outcome = ["state": .string("unverifiable"), "reason": .string(reason.rawValue),
                               "candidates": .number(Double(candidates.count))]
                }
                var bound: JSONValue = .null
                if let face = use.binding {
                    bound = .object([
                        "selector": .string(use.selector ?? ""),
                        "provider": .string(face.provider), "revision": .string(face.revision),
                        "familyID": .string(face.familyID), "faceID": .string(face.faceID),
                        "faceIndex": .number(Double(face.faceIndex)), "file": .string(face.file),
                        "sha256": .string(face.sha256), "license": .string(face.license),
                    ])
                }
                fontEntries.append(.object([
                    "use": .string(use.role.rawValue),
                    "requested": .object([
                        "familyName": .string(binding.request.familyName), "faceID": .string(binding.request.faceID),
                        "weight": .number(Double(use.weight)), "italic": .bool(use.italic),
                        "sizePt": .number(binding.request.size),
                    ]),
                    "bound": bound,
                    "verified": .object(outcome),
                ]))
            }
            var paintEntries: [JSONValue] = []
            for use in tiles {
                let fill = use.fills[mode]!
                let names = ["background", "primary", "secondary", "tertiary"]
                paintEntries.append(.object([
                    "use": .string(use.role.rawValue), "binding": .string(use.binding),
                    "pattern": .string(use.pattern.id), "key": .string(use.pattern.key),
                    "catalog": .string("\(use.paint.catalog)@\(use.paint.catalogVersion)"),
                    "catalogDigest": .string(use.paint.catalogDigest),
                    "catalogSHA256": use.paint.catalogSHA256.map(JSONValue.string) ?? .null,
                    "catalogFile": .string(use.catalogFile),
                    "fallback": use.paint.fallback.map { path in .object([
                        "token": .string(path.description),
                        "color": .string(use.fallbackColors?[mode] ?? ""),
                        "allowed": .bool(sheet.targets.paintFallback == "allowed" && use.paint.required != true),
                    ]) } ?? .null,
                    "targets": .object(Dictionary(uniqueKeysWithValues: ["css", "typst"].map { target in
                        (target, JSONValue.string(Self.drawsTile(use, target: target) ? "tile"
                            : exportFindings(target: target).contains { $0.subject == use.role.rawValue } ? "refused" : "fallback"))
                    })),
                    "placement": .object([
                        "anchorPx": .array([.number(fill.anchorX), .number(fill.anchorY)]),
                        "phase": .array([.number(fill.phaseX), .number(fill.phaseY)]),
                        "rotationDegrees": .number(fill.rotation),
                        "convention": .string("paint"),
                    ]),
                    "cell": .object([
                        "px": .number(fill.cellWidth), "pt": .number(fill.cellWidth * sheet.targets.typst.ptPerPx),
                        "source": .string(use.paint.cell.description),
                    ].merging(use.paint.cellHeight.map { path in [
                        "heightPx": JSONValue.number(fill.cellHeight),
                        "heightPt": .number(fill.cellHeight * sheet.targets.typst.ptPerPx),
                        "heightSource": .string(path.description),
                    ] } ?? [:]) { a, _ in a }),
                    "channels": .object(Dictionary(uniqueKeysWithValues: use.pattern.channels.map { channel in
                        (names[channel.rawValue], JSONValue.object([
                            "token": .string(use.paint.channels[names[channel.rawValue]]?.description ?? ""),
                            "color": .string((try? fill.colors[channel]!.hex()) ?? ""),
                        ]))
                    })),
                ]))
            }
            let contrast = Self.tileContrast(resolved, tiles: tiles).filter { $0.mode == mode }
            paintEntries = paintEntries.map { entry in
                guard case .object(var members) = entry,
                      let found = contrast.first(where: { $0.use.binding == members["binding"]?.stringValue }) else { return entry }
                members["textContrast"] = .object([
                    "text": .string(found.text), "lowestChannel": .string(found.channel),
                    "ratio": .number((found.ratio * 100).rounded() / 100),
                ])
                return .object(members)
            }
            let keys = outputKey(mode: mode, renderer: renderer, availability: availability, purpose: purpose)
            modes[mode == .light ? "light" : "dark"] = .object([
                "paper": .string(resolvedMode.paper.hex),
                "tableRule": .object(["width": .string(Self.tableRule), "color": .string(tableRuleColor(mode: mode))]),
                "roles": .array(roleEntries),
                "fonts": .array(fontEntries),
                "paints": .array(paintEntries),
                "keys": .object(["text": .string(keys.text), "paint": .string(keys.paint), "output": .string(keys.output)]),
                "fontDiagnostics": .array(evidence.diagnostics.map(JSONValue.string)),
                "exportFindings": .object(Dictionary(uniqueKeysWithValues: ["css", "typst"].map { target in
                    (target, JSONValue.array(exportFindings(target: target).map { .string($0.description) }))
                })),
            ])
        }
        let root: JSONValue = .object([
            "format": .string("swift-styles.protocol/1"),
            "name": .string(name),
            "profile": .string(profile),
            "styleIdentity": .string(resolved.styleIdentity),
            "revision": .number(Double(resolved.revision)),
            "units": .object([
                "pxPerRem": .number(sheet.targets.css.pxPerRem), "ptPerPx": .number(sheet.targets.typst.ptPerPx),
            ]),
            "modes": .object(modes),
            "diagnostics": .array(diagnostics.map { .string($0.description) }),
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(root)
    }

    /// A length in theme, CSS and Typst units; converted once at each boundary.
    private func length(_ value: ThemeLength) -> JSONValue {
        let px = value.unit == .rem ? value.value * sheet.targets.css.pxPerRem : value.value
        return .object([
            "theme": .string("\(TypstNumber.format(value.value))\(value.unit.rawValue)"),
            "css": .string("\(TypstNumber.format(value.value))\(value.unit.rawValue)"),
            "px": .number(px),
            "typst": .string("\(TypstNumber.format(px * sheet.targets.typst.ptPerPx))pt"),
        ])
    }
}
