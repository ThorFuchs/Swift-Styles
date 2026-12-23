// SPDX-License-Identifier: Apache-2.0
// The portable half of the diagram profile: no font provider is needed to read it.
import DesignTokensCore
import Foundation
import Testing

private let contexts: [[String: String]] = [[:], ["theme": "editorial"], ["theme": "midnight"]]

@Test func diagramProfileCoversTheEightRolesOnce() throws {
    let roles = try DiagramProfile.v1.styleBindings().typographyRoles
    let expected = ["axisLabel", "legendLabel", "nodeLabel", "edgeLabel", "dayLabel", "mapLabel", "swatchCaption", "chartTitle"]
        .map { "component.\($0).typography" }
    #expect(roles.map(\.description) == expected)
    for context in contexts {
        let theme = try DiagramProfile.v1.resolver().resolveStrict(context: context)
        // Read from the theme, so a role that no list names would show up here.
        let inTheme = theme.values.keys.map(\.description).filter { $0.hasPrefix("component.") && $0.hasSuffix(".typography") }
        #expect(inTheme.sorted() == expected.sorted(), "\(context)")
        for role in roles {
            #expect(theme.typography(role) == TypographyStyle(fontFamily: "Source Sans 3", fontSize: 16, fontWeight: 400,
                                                              letterSpacing: 0, lineHeight: 1.25), "\(context) \(role)")
        }
    }
}

@Test func diagramProfileChangesOnlyTheFamilyNameOfX07B() throws {
    for context in contexts {
        let old = try DTCGResolver.candidate().resolvePortable(context: context)
        let new = try DiagramProfile.v1.resolver().resolveStrict(context: context)
        #expect(old.name == new.name && Set(old.values.keys) == Set(new.values.keys))
        for (path, value) in old.values {
            switch value {
            case .fontFamily(let name):
                #expect(name == "Liberation Sans" && new[path] == .fontFamily("Source Sans 3"))
            case .typography(var style):
                #expect(style.fontFamily == "Liberation Sans")
                style.fontFamily = "Source Sans 3"
                #expect(new[path] == .typography(style))
            default:
                #expect(new[path] == value, "\(path)")
            }
        }
    }
}

@Test func diagramProfileIsStoredByNameAndUnknownNamesFail() throws {
    #expect(String(decoding: try JSONEncoder().encode([DiagramProfile.v1]), as: UTF8.self) == #"["diagram-v1"]"#)
    #expect(try JSONDecoder().decode([DiagramProfile].self, from: Data(#"["diagram-v1"]"#.utf8)) == [.v1])
    #expect(throws: DecodingError.self) { try JSONDecoder().decode([DiagramProfile].self, from: Data(#"["diagram-v2"]"#.utf8)) }
    #expect(throws: DesignTokenError.unknownContext("theme=noon")) {
        try DiagramProfile.v1.resolver().resolveStrict(context: ["theme": "noon"])
    }
    // The older bundled theme stays in its own, unversioned profile.
    #expect(try DTCGResolver.candidate().profile() == .legacyUnversioned)
}
