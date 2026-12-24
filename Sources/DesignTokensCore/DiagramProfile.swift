// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A versioned diagram profile: one DTCG theme, its style roles and, with the trait
/// `FontResolution` of the `DesignTokens` product, the font bindings made for that theme.
///
/// A profile is always chosen by name and never a default. ``DTCGResolver/candidate()`` (X07B) and
/// ``DTCGResolver/typographyCandidate()`` (CT-D01) are unchanged, and nothing moves a document from
/// them to a profile. A published version keeps its values; a change of values is a new case.
///
/// Store ``rawValue`` to record the choice. An unknown name fails to decode.
///
/// ```swift
/// let profile = DiagramProfile.v1
/// let theme = try profile.resolver().resolveStrict(context: ["theme": "midnight"])
/// theme.typography("component.chartTitle.typography")   // Source Sans 3, 16 px, 400
/// ```
public enum DiagramProfile: String, Hashable, Sendable, Codable, CaseIterable {
    /// The X07B theme (contexts `editorial`, the default, and `midnight`) with Source Sans 3 as the
    /// family name of all eight typography roles. Every other value equals X07B.
    case v1 = "diagram-v1"
    /// Rounded marks, small gaps and a light gradient on white or near black, in the system colours that Apple
    /// publishes, with Inter. The contexts keep their names: `editorial`, the default, is the light one and
    /// `midnight` the dark one, so profile and context are chosen separately. See ``DiagramShape``.
    ///
    /// Inter is in the Sans pack of Swift-Fonts. A host that does not link it gets `packNotLinked`.
    case rounded = "diagram-rounded-v1"

    /// The profile's DTCG 2025.10 resolver document.
    public func resolver() throws -> DTCGResolver {
        try DTCGResolver(data: Bundle.module.resourceData("\(rawValue)-resolver"))
    }

    /// The roles, palette order and protected inputs of the profile. `typographyRoles` lists the
    /// eight typography roles, each once.
    public func styleBindings() throws -> StyleBindings {
        switch self {
        case .v1: try StyleBindings.candidate()  // The same roles and paths as X07B.
        case .rounded: try JSONDecoder().decode(StyleBindings.self, from: Bundle.module.resourceData("\(rawValue)-bindings"))
        }
    }
}
