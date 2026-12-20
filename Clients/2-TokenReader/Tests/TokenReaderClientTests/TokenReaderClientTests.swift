// SPDX-License-Identifier: Apache-2.0
import DesignTokensCore
import TokenReaderClient
import Testing

@Test func familyNamesAreReadAsWritten() throws {
    #expect(try candidateFamilies() == ["font.body": "Source Sans 3", "font.code": "Cascadia Mono", "font.emphasis": "Source Sans 3"])
}

@Test func x07bCandidateResolvesPortably() throws {
    let theme = try DTCGResolver.candidate().resolvePortable(context: ["theme": "midnight"])
    let bindings = try StyleBindings.candidate()
    #expect(bindings.value(of: "strokeWidth", in: theme) == .dimension(2))
    #expect(bindings.categoricalPalette(in: theme).count == 3)
}

@Test func bodyRoleFromTokens() throws {
    let body = try bodyFromTokens()
    #expect(body.font?.family == "Source Sans 3" && body.size?.value == 16)
}
