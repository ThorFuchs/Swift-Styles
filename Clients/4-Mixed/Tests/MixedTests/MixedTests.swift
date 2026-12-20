// SPDX-License-Identifier: Apache-2.0
import ModelOnly
import Renderer
import Testing

@Test func modelTargetResolvesThemes() throws {
    #expect(try themeCount() == 6)
}

@Test func rendererResolvesFacesThroughTheUnifiedTrait() throws {
    #expect(try codeFace() == "cascadia-mono/regular@10.5pt")
}
