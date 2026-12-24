// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An output language a theme is written in. More targets can be added
/// without changing existing code, so this isn't an enum.
public struct ThemeTarget: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// ``CSSThemeProjector``, with ``CSSPageProjector`` for the pages.
    public static let css = ThemeTarget(rawValue: "css")
    /// ``TypstThemeProjector``, with ``TypstPageProjector`` for the pages.
    public static let typst = ThemeTarget(rawValue: "typst")
    /// ``LaTeXThemeProjector``, with ``LaTeXPageProjector`` for the pages.
    public static let latex = ThemeTarget(rawValue: "latex")
    /// ``DOCXThemeProjector``, with ``DOCXPageProjector`` for the pages.
    public static let docx = ThemeTarget(rawValue: "docx")
    /// ``ODTThemeProjector``, with ``ODTPageProjector`` for the pages.
    public static let odt = ThemeTarget(rawValue: "odt")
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
        case .latex: return Self.latex(property, of: role)
        case .docx: return Self.office(property, of: role, program: "Word")
        case .odt: return Self.office(property, of: role, program: "OpenDocument")
        default: return nil
        }
    }

    private static func css(
        _ property: DocumentStyleProperty, of role: DocumentStyleRole
    ) -> ThemePropertySupport {
        if role.isPageFurniture { return .external("The style sheet of the page style writes this role.") }
        if role.isDiagramPart { return .external("The diagram engine draws the parts of a diagram.") }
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
        if role.isDiagramPart { return .external("The diagram engine draws the parts of a diagram.") }
        switch (role, property) {
        case (.body, .measure): return .external("The page decides the line length in Typst.")
        case (.diagram, .font), (.diagram, .foreground), (.diagram, .size), (.diagram, .palette):
            return .external("The diagram renderer draws labels and data series before Typst places the result.")
        case (.taskListItem, _):
            return .unsupported("The Typst module has no rule for the text of task items.")
        case (.rendererDiagnostic, _), (.unsupportedContent, _):
            return .unsupported("The Typst module has no rule for placeholders.")
        case (.unorderedList, .markerPosition), (.orderedList, .markerPosition):
            return .unsupported("List markers always hang outside the text in Typst.")
        case (.listItem, .alignment), (.tableBodyCell, .alignment):
            return .unsupported("The Typst module doesn't align this role.")
        case (.paragraph, .before):
            return .unsupported("Typst has one gap between paragraphs; the module takes it from the space after.")
        case (.footnote, .after):
            return .unsupported("Footnotes stand at the end of the page in Typst.")
        case (.image, .measure), (.diagram, .measure):
            return .unsupported("The Typst module doesn't limit the width of figures.")
        default: return .applied
        }
    }

    private static func latex(
        _ property: DocumentStyleProperty, of role: DocumentStyleRole
    ) -> ThemePropertySupport {
        if role.isPageFurniture { return .external("The package of the page style writes this role.") }
        if role.isDiagramPart { return .external("The diagram engine draws the parts of a diagram.") }
        switch (role, property) {
        case (.body, .measure): return .external("The page decides the line length in LaTeX.")
        case (.diagram, .font), (.diagram, .foreground), (.diagram, .size), (.diagram, .palette):
            return .external("The diagram renderer draws labels and data series before LaTeX places the result.")
        case (.rendererDiagnostic, _), (.unsupportedContent, _):
            return .unsupported("The LaTeX package has no command for placeholders.")
        case (.inlineMath, .font), (.displayMath, .font):
            return .unsupported("LaTeX sets formulas in its math font.")
        case (.displayMath, .alignment):
            return .unsupported("LaTeX centers formulas, or sets them flush left with the class option fleqn.")
        case (.tableBodyCell, .alignment):
            return .unsupported("The columns of a LaTeX table decide the alignment.")
        case (.footnote, .after):
            return .unsupported("Footnotes stand at the end of the page in LaTeX.")
        default: return .applied
        }
    }

    /// Word and OpenDocument have nearly the same styles. They differ in formulas:
    /// Word's are text, OpenDocument's are objects with a look of their own.
    private static func office(
        _ property: DocumentStyleProperty, of role: DocumentStyleRole, program: String
    ) -> ThemePropertySupport {
        if role.isPageFurniture { return .external("The parts of the page style write this role.") }
        if role.isDiagramPart { return .external("The diagram engine draws the parts of a diagram.") }
        switch (role, property) {
        case (.body, .measure): return .external("The page decides the line length in \(program).")
        case (.diagram, .font), (.diagram, .foreground), (.diagram, .size), (.diagram, .palette):
            return .external("The diagram renderer draws labels and data series before \(program) places the result.")
        case (_, .radius):
            return .unsupported("Boxes in \(program) have square corners.")
        case (.inlineMath, .font), (.displayMath, .font):
            return .unsupported("\(program) sets formulas in its math font.")
        case (.inlineMath, _) where program == "OpenDocument",
            (.displayMath, .foreground) where program == "OpenDocument",
            (.displayMath, .size) where program == "OpenDocument":
            return .unsupported("A formula in OpenDocument is an object that doesn't take the styles of the text.")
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
