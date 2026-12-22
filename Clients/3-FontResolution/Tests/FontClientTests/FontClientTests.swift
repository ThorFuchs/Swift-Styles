// SPDX-License-Identifier: Apache-2.0
import DesignTokens
import FontClient
import Foundation
import Testing
import Typography

@Test func legacyFontCaseEncodesAsOnMain() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = String(decoding: try encoder.encode(legacyTheme()), as: UTF8.self)
    #expect(json == #"{"name":"editorial","values":["font.body",{"font":{"_0":{"family":"inter","italic":false,"weight":400}}}]}"#)
}

@Test func bodyResolvesToTheAdmittedFace() throws {
    let body = try bodyFace()
    #expect(body.style.fontFamily == "Source Sans 3")
    #expect(body.binding.query == .selector("sans.source"))
    #expect(body.face.faceID == "source-sans-3/regular" && body.sizePoints == 12)
}
