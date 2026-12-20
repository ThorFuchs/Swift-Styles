// SPDX-License-Identifier: Apache-2.0
import FontIntegration

public func codeFace() throws -> String {
    let face = try candidateFace("font.code")
    return "\(face.faceID)@\(face.points)pt"
}
