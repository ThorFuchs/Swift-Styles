// SPDX-License-Identifier: Apache-2.0
import DesignTokens
import Typography

/// Face ID and point size of a candidate typography role.
public func candidateFace(_ role: String) throws -> (faceID: String, points: Double) {
    let resolved = try DTCGResolver.typographyCandidate().resolve()
        .resolveTypography(TokenPath(role), bindings: FontBindings.candidate(), resolver: FaceResolver.bundled())
    return (resolved.face.faceID, resolved.sizePoints)
}

/// The resolved face of a candidate typography role, as Typography's own type.
public func facadeFace(_ role: String) throws -> ResolvedFace {
    try DTCGResolver.typographyCandidate().resolve()
        .resolveTypography(TokenPath(role), bindings: FontBindings.candidate(), resolver: FaceResolver.bundled()).face
}
