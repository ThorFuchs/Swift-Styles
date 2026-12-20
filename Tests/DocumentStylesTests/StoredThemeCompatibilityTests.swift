import DocumentStyles
import Foundation
import Testing

// Stored themes are the compatibility boundary of the resource evidence test
// model: adding the model must leave their JSON and style identities as they
// were on main at 4b0fbc6.

/// Petrol as `StyleTheme.jsonData()` wrote it on main at 4b0fbc6.
private let storedPetrolJSON = #"""
    {
      "category" : "Editorial",
      "colors" : [
        {
          "dark" : "#1D3438",
          "id" : "color/paper",
          "label" : "Paper",
          "light" : "#F8F7F2"
        },
        {
          "dark" : "#EFF3EF",
          "id" : "color/ink",
          "label" : "Ink",
          "light" : "#193338"
        },
        {
          "dark" : "#A1D4CD",
          "id" : "color/accent",
          "label" : "Accent",
          "light" : "#17636A"
        },
        {
          "dark" : "#B8D0CA",
          "id" : "color/muted",
          "label" : "Muted Ink",
          "light" : "#536B6A"
        },
        {
          "dark" : "#54756F",
          "id" : "color/rule",
          "label" : "Rule",
          "light" : "#B1CEC6"
        },
        {
          "dark" : "#263D3E",
          "id" : "color/code",
          "label" : "Code Background",
          "light" : "#E7F0EA"
        },
        {
          "alias" : "color/accent",
          "dark" : "",
          "id" : "color/heading",
          "label" : "Heading",
          "light" : ""
        },
        {
          "alias" : "color/accent",
          "dark" : "",
          "id" : "color/link",
          "label" : "Link",
          "light" : ""
        }
      ],
      "fonts" : [
        {
          "fallback" : "serif",
          "family" : "Georgia",
          "id" : "font/body",
          "label" : "Body Serif"
        },
        {
          "fallback" : "sans-serif",
          "family" : "Helvetica Neue",
          "id" : "font/display",
          "label" : "Display Sans"
        },
        {
          "fallback" : "monospace",
          "family" : "Menlo",
          "id" : "font/code",
          "label" : "Code Mono"
        }
      ],
      "formatVersion" : 1,
      "id" : "00000000-0000-4000-8000-000000000101",
      "name" : "Petrol",
      "origin" : "builtin",
      "revision" : 1,
      "scales" : [
        {
          "id" : "scale/body",
          "kind" : "Type Size",
          "label" : "Body Medium",
          "value" : 17
        },
        {
          "id" : "scale/heading-1",
          "kind" : "Type Size",
          "label" : "Heading XL",
          "value" : 34
        },
        {
          "id" : "scale/heading-2",
          "kind" : "Type Size",
          "label" : "Heading Large",
          "value" : 25
        },
        {
          "id" : "scale/heading-3",
          "kind" : "Type Size",
          "label" : "Heading Medium",
          "value" : 21
        },
        {
          "id" : "scale/spacing-3",
          "kind" : "Spacing",
          "label" : "Spacing 3",
          "value" : 16
        },
        {
          "id" : "scale/leading",
          "kind" : "Leading",
          "label" : "Editorial Leading",
          "value" : 1.5
        },
        {
          "id" : "scale/measure",
          "kind" : "Measure",
          "label" : "Reading Measure",
          "value" : 720
        }
      ],
      "styles" : [
        {
          "foregroundRef" : "color/paper",
          "role" : "document.paper"
        },
        {
          "fontRef" : "font/body",
          "foregroundRef" : "color/ink",
          "role" : "body",
          "sizeRef" : "scale/body"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/heading",
          "role" : "heading.1",
          "sizeRef" : "scale/heading-1"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/heading",
          "role" : "heading.2",
          "sizeRef" : "scale/heading-2"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/heading",
          "role" : "heading.3",
          "sizeRef" : "scale/heading-3"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/ink",
          "role" : "heading.4",
          "sizeRef" : "scale/heading-3"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/ink",
          "role" : "heading.5",
          "sizeRef" : "scale/heading-3"
        },
        {
          "fontRef" : "font/display",
          "foregroundRef" : "color/ink",
          "role" : "heading.6",
          "sizeRef" : "scale/body"
        },
        {
          "foregroundRef" : "color/link",
          "role" : "link"
        },
        {
          "foregroundRef" : "color/ink",
          "role" : "blockquote",
          "surfaceRef" : "surface/quote"
        },
        {
          "fontRef" : "font/code",
          "foregroundRef" : "color/ink",
          "role" : "code-block",
          "sizeRef" : "scale/body",
          "surfaceRef" : "surface/code"
        },
        {
          "foregroundRef" : "color/ink",
          "role" : "table.header-cell",
          "surfaceRef" : "surface/table"
        }
      ],
      "summary" : "A refined theme with measured typography, calm surfaces and a distinctive petrol accent.",
      "surfaces" : [
        {
          "dark" : "#1D3438",
          "darkSecondary" : "#2E5B59",
          "id" : "surface/paper",
          "label" : "Quiet Paper",
          "light" : "#F8F7F2",
          "lightSecondary" : "#E6EFE8"
        },
        {
          "dark" : "#214D4A",
          "darkSecondary" : "#467F78",
          "id" : "surface/sage",
          "label" : "Sage Wash",
          "light" : "#E3EDE6",
          "lightSecondary" : "#B5D4C6"
        },
        {
          "dark" : "#263D3E",
          "darkSecondary" : "#395C5A",
          "id" : "surface/code",
          "label" : "Code Panel",
          "light" : "#E7F0EA",
          "lightSecondary" : "#D2E2DA"
        },
        {
          "dark" : "#29484A",
          "darkSecondary" : "#3D6961",
          "id" : "surface/quote",
          "label" : "Quiet Quote",
          "light" : "#F0F5EB",
          "lightSecondary" : "#D7E6DD"
        },
        {
          "dark" : "#2C5050",
          "darkSecondary" : "#477B71",
          "id" : "surface/table",
          "label" : "Table Header",
          "light" : "#DFECE6",
          "lightSecondary" : "#BDDBD0"
        }
      ]
    }
    """#

@Suite("Stored themes stay unchanged")
struct StoredThemeCompatibilityTests {
    /// `styleIdentity` of every built-in theme on main at 4b0fbc6.
    static let identities: [String: String] = [
        "00000000-0000-4000-8000-000000000101": "067ec847ad7f75287013af3c220783189db6f0af28de40b253740c51c0d8fe33",
        "00000000-0000-4000-8000-000000000102": "c0fa7a47f2dd722748d1d946cf8e7b3a8d4efe89ac949c7adeaf9fcf346363fd",
        "00000000-0000-4000-8000-000000000103": "ecc97651debfbcf4ca1f1362ad9119fd03d6f137e19ff2fc77acd0237b4f7297",
        "00000000-0000-4000-8000-000000000104": "b16070d1d112909ec9596205d7bc76a8dca6735a4f637147e54dd04f464768ff",
        "00000000-0000-4000-8000-000000000105": "4026294723466b645c1167dcd6996fb51bc4837ff3d6cf3f1ee51e871ddb8582",
        "00000000-0000-4000-8000-000000000106": "fc35efa18b42530f5d695f0e26a6c6640f7122a8573093854a0357382e3be0ea",
        "00000000-0000-4000-8000-000000000201": "81d405474ad0a57dab23e2a5e4feaded17b7d072b73c8c1687677a559d61a2ab",
        "00000000-0000-4000-8000-000000000202": "b1e4b6b615a4ba8eb40e82d7669933d762caf599c68a40c7ecc155b071344e52",
        "00000000-0000-4000-8000-000000000203": "e8a3e284c8d754429d392018787300197b16a085d53695e47ad62f29122c6c0e",
        "00000000-0000-4000-8000-000000000204": "5de3f1a7d78b703bf1574b95a4e71ecf459e758d13fcb6bac693fd6cd99ce6e9",
    ]

    @Test func storedThemeJSONRoundTripsByteForByte() throws {
        let stored = Data(storedPetrolJSON.utf8)
        let theme = try StyleTheme.decode(stored)
        #expect(try theme.jsonData() == stored)
        #expect(try BuiltinThemes.all[0].jsonData() == stored)
    }

    @Test func builtInStyleIdentitiesAreUnchanged() throws {
        let themes = BuiltinThemes.all + BuiltinThemes.readerPresets
        #expect(themes.count == Self.identities.count)
        for theme in themes {
            #expect(try ResolvedTheme(theme).styleIdentity == Self.identities[theme.id.uuidString])
        }
    }
}
