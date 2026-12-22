// SPDX-License-Identifier: Apache-2.0
import ModelOnly
import HostTypography
import Renderer
import Testing

@Test func modelTargetResolvesThemes() throws {
    #expect(try themeCount() == 6)
}

@Test func rendererResolvesFacesThroughTheUnifiedTrait() throws {
    #expect(try codeFace() == "cascadia-mono/regular@10.5pt")
}

@Test func aHostRequiringTypography03SharesOneProviderWithTheFacade() throws {
    let host = try hostCodeFace(), facade = try facadeCodeFace()
    #expect(host == facade)
    #expect(host.faceID == "cascadia-mono/regular")
}
