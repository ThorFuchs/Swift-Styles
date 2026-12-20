// SPDX-License-Identifier: Apache-2.0
// Spells the published DesignTokens API exactly as a current consumer does.
import DesignTokens
import Typography

public func legacyTheme() -> Theme {
    Theme(name: "editorial", values: ["font.body": .font(FontReference(family: "inter"))])
}

/// `font.body` of the CT-D01 candidate resolved to one exact face through the one resolver.
public func bodyFace() throws -> ResolvedTypography {
    try DTCGResolver.typographyCandidate().resolve()
        .resolveTypography("font.body", bindings: FontBindings.candidate(), resolver: FaceResolver.bundled())
}
