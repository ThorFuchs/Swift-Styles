// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An output language a theme is written in. More targets can be added
/// without changing existing code, so this isn't an enum.
public struct ThemeTarget: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// ``CSSThemeProjector``.
    public static let css = ThemeTarget(rawValue: "css")
    /// ``TypstThemeProjector``, with ``TypstPageProjector`` for the pages.
    public static let typst = ThemeTarget(rawValue: "typst")
}

/// What a target does with a property that a role permits.
public enum ThemePropertySupport: Equatable, Sendable {
    /// The projector writes the value.
    case applied
    /// Another part of the document pipeline is responsible for the value,
    /// so the projector leaves it out on purpose.
    case external(String)
    /// The projector drops the value.
    case unsupported(String)
}

/// A value that a theme sets and a target drops.
public struct ThemePropertyLoss: Equatable, Hashable, Sendable {
    public let target: ThemeTarget
    public let role: DocumentStyleRole
    public let property: DocumentStyleProperty
    /// Why the value doesn't arrive, in English.
    public let reason: String

    public init(target: ThemeTarget, role: DocumentStyleRole, property: DocumentStyleProperty, reason: String) {
        self.target = target
        self.role = role
        self.property = property
        self.reason = reason
    }
}

extension ThemeTarget {
    /// What the target does with a property of a role, or `nil` if the role
    /// doesn't permit the property or the target is unknown here.
    ///
    /// `applied` means that the generated style sheet or module carries the
    /// value. Whether it shows also depends on the document's markup, such as
    /// the class names of an HTML writer.
    public func support(
        for property: DocumentStyleProperty, of role: DocumentStyleRole
    ) -> ThemePropertySupport? {
        guard role.properties.contains(property) else { return nil }
        switch self {
        case .css: return Self.css(property, of: role)
        case .typst: return Self.typst(property, of: role)
        default: return nil
        }
    }

    private static func css(
        _ property: DocumentStyleProperty, of role: DocumentStyleRole
    ) -> ThemePropertySupport {
        if role.isPageFurniture { return .unsupported("The style sheet has no pages, so nothing shows this role.") }
        switch (role, property) {
        case (.taskListItem, .itemSpacing):
            return .unsupported("CSS uses the spacing of ordinary list items for task items too.")
        case (.checkedMarker, .surface), (.uncheckedMarker, .surface):
            return .unsupported("The browser draws the checkbox and gives its box no background color.")
        default: return .applied
        }
    }

    private static func typst(
        _ property: DocumentStyleProperty, of role: DocumentStyleRole
    ) -> ThemePropertySupport {
        if role.isPageFurniture { return .external("The module of the page style writes this role.") }
        if role.isAlert { return .unsupported("The Typst module has no rule for alerts.") }
        switch (role, property) {
        case (.body, .measure): return .external("The page decides the line length in Typst.")
        case (.diagram, .font), (.diagram, .foreground), (.diagram, .size), (.diagram, .palette):
            return .external("The diagram renderer draws labels and data series before Typst places the result.")
        case (.taskListItem, _), (.checkedMarker, _), (.uncheckedMarker, _):
            return .unsupported("The Typst module has no rule for task items and their boxes.")
        case (.rendererDiagnostic, _), (.unsupportedContent, _):
            return .unsupported("The Typst module has no rule for placeholders.")
        case (.unorderedList, .markerPosition), (.orderedList, .markerPosition):
            return .unsupported("List markers always hang outside the text in Typst.")
        case (.quote, .leading), (.listItem, .leading), (.footnote, .leading):
            return .unsupported("The Typst module sets the line height only for paragraphs and headings.")
        case (.listItem, .alignment), (.tableBodyCell, .alignment):
            return .unsupported("The Typst module doesn't align this role.")
        case (.table, .surface), (.tableBodyCell, .surface):
            return .unsupported("The Typst module fills table rows only.")
        case (.paragraph, .before):
            return .unsupported("Typst has one gap between paragraphs; the module takes it from the space after.")
        case (.thematicBreak, .before), (.thematicBreak, .after), (.figureCaption, .before),
            (.figureCaption, .after), (.footnote, .before), (.footnote, .after):
            return .unsupported("The Typst module doesn't set the space around this role.")
        case (.image, .measure), (.diagram, .measure):
            return .unsupported("The Typst module doesn't limit the width of figures.")
        case (.strikethrough, .decoration):
            return .unsupported("The Typst module always strikes this text through.")
        default: return .applied
        }
    }
}

extension ResolvedTheme {
    /// The values the theme sets and the target drops, in the order of the
    /// roles. Defaults that the theme doesn't set aren't reported, and
    /// neither are values another part of the pipeline takes.
    public func losses(in target: ThemeTarget) -> [ThemePropertyLoss] {
        DocumentStyleRole.allCases.flatMap { role in
            DocumentStyleProperty.allCases.compactMap { property in
                guard assignedProperties[role]?.contains(property) == true,
                    case .unsupported(let reason)? = target.support(for: property, of: role)
                else { return nil }
                return ThemePropertyLoss(target: target, role: role, property: property, reason: reason)
            }
        }
    }
}
