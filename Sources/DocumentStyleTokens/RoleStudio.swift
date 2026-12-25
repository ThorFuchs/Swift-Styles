// SPDX-License-Identifier: Apache-2.0
// Assigning styles: which style each document role uses, where every property comes from, and the
// edits that change it. Edits write the style document only; the compile stays the validator.
import DesignTokensCore
import DocumentStyles
import Foundation

/// A property a ``StyleDefinition`` can set, as the studio lists it.
public enum StyleStudioProperty: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case typography, font, foreground, surface, spaceBefore, spaceAfter
    case paddingBlock, paddingInline, border, borderTop, borderEnd, borderBottom, borderStart, radius
    case size, leading, weight, slant, decoration, alignment, measure, firstLineIndent, indent, itemSpacing
    case markerPosition, marker, palette

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .typography: "Text Style"
        case .font: "Font"
        case .foreground: "Text Color"
        case .surface: "Surface"
        case .spaceBefore: "Space Before"
        case .spaceAfter: "Space After"
        case .paddingBlock: "Padding Above and Below"
        case .paddingInline: "Padding Beside"
        case .border: "Border"
        case .borderTop: "Border Top"
        case .borderEnd: "Border End"
        case .borderBottom: "Border Bottom"
        case .borderStart: "Border Start"
        case .radius: "Corner Radius"
        case .size: "Size"
        case .leading: "Line Height"
        case .weight: "Weight"
        case .slant: "Slant"
        case .decoration: "Decoration"
        case .alignment: "Alignment"
        case .measure: "Widest Line"
        case .firstLineIndent: "First Line Indent"
        case .indent: "Indent"
        case .itemSpacing: "Space Between Items"
        case .markerPosition: "Marker Position"
        case .marker: "Marker"
        case .palette: "Palette"
        }
    }

    /// The role property the compiler needs before it applies this one.
    public var roleProperty: DocumentStyleProperty {
        switch self {
        case .typography: .size
        case .font: .font
        case .foreground: .foreground
        case .surface: .surface
        case .spaceBefore: .before
        case .spaceAfter: .after
        case .paddingBlock, .paddingInline: .padding
        case .border, .borderTop, .borderEnd, .borderBottom, .borderStart: .border
        case .radius: .radius
        case .size: .size
        case .leading: .leading
        case .weight: .weight
        case .slant: .slant
        case .decoration: .decoration
        case .alignment: .alignment
        case .measure: .measure
        case .firstLineIndent: .firstLineIndent
        case .indent: .indent
        case .itemSpacing: .itemSpacing
        case .markerPosition: .markerPosition
        case .marker: .markerKind
        case .palette: .palette
        }
    }

    /// The words a property chooses from, or `nil` when its value names a token or a resource.
    public var keywords: [String]? {
        switch self {
        case .weight: StyleFontWeight.allCases.map(\.rawValue)
        case .slant: StyleFontSlant.allCases.map(\.rawValue)
        case .decoration: StyleTextDecoration.allCases.map(\.rawValue)
        case .alignment: StyleAlignment.allCases.map(\.rawValue)
        case .markerPosition: StyleMarkerPosition.allCases.map(\.rawValue)
        case .marker: StyleMarkerKind.allCases.map(\.rawValue)
        default: nil
        }
    }

    /// Whether the property needs ``StyleSheetDocument/extendedFormat``.
    var isExtended: Bool {
        switch self {
        case .typography, .font, .foreground, .surface, .spaceBefore, .spaceAfter, .paddingBlock, .paddingInline, .border,
            .borderTop, .borderEnd, .borderBottom, .borderStart, .radius: false
        default: true
        }
    }

    /// The token type a value must have, or `nil` when the value is a keyword or names a resource binding.
    public var tokenKind: StudioToken.Kind? {
        switch self {
        case .typography: .typography
        case .foreground: .color
        case .spaceBefore, .spaceAfter, .paddingBlock, .paddingInline, .radius, .size, .measure, .firstLineIndent, .indent,
            .itemSpacing: .dimension
        case .leading: .number
        case .border, .borderTop, .borderEnd, .borderBottom, .borderStart: .border
        case .font, .surface, .weight, .slant, .decoration, .alignment, .markerPosition, .marker, .palette: nil
        }
    }

    func field(of style: StyleDefinition) -> StyleField<String> {
        switch self {
        case .typography: Self.text(style.typography)
        case .font: style.font
        case .foreground: Self.text(style.foreground)
        case .surface: style.surface
        case .spaceBefore: Self.text(style.spaceBefore)
        case .spaceAfter: Self.text(style.spaceAfter)
        case .paddingBlock: Self.text(style.paddingBlock)
        case .paddingInline: Self.text(style.paddingInline)
        case .border: Self.text(style.border)
        case .borderTop: Self.text(style.borderTop)
        case .borderEnd: Self.text(style.borderEnd)
        case .borderBottom: Self.text(style.borderBottom)
        case .borderStart: Self.text(style.borderStart)
        case .radius: Self.text(style.radius)
        case .size: Self.text(style.size)
        case .leading: Self.text(style.leading)
        case .measure: Self.text(style.measure)
        case .firstLineIndent: Self.text(style.firstLineIndent)
        case .indent: Self.text(style.indent)
        case .itemSpacing: Self.text(style.itemSpacing)
        case .weight: Self.word(style.weight)
        case .slant: Self.word(style.slant)
        case .decoration: Self.word(style.decoration)
        case .alignment: Self.word(style.alignment)
        case .markerPosition: Self.word(style.markerPosition)
        case .marker: Self.word(style.marker)
        case .palette: style.palette
        }
    }

    private static func word<Word: RawRepresentable<String>>(_ field: StyleField<Word>) -> StyleField<String> {
        switch field {
        case .inherit: .inherit
        case .remove: .remove
        case .value(let word): .value(word.rawValue)
        }
    }

    private static func text(_ field: StyleField<TokenPath>) -> StyleField<String> {
        switch field {
        case .inherit: .inherit
        case .remove: .remove
        case .value(let path): .value(path.description)
        }
    }
}

public enum StyleAssignmentError: Error, Equatable, Sendable {
    /// Paper has no style; its color is `paper.background`.
    case roleReserved(String)
    case styleNotFound(String)
    case styleExists(String)
    case invalidStyleName(String)
    /// The new parent already inherits from the style.
    case styleCycle(String)
    /// Roles are assigned to the style or other styles inherit from it.
    case styleInUse(String)
    case propertyNotAllowed(property: String, role: String)
    /// No token of the needed type, or no resource binding, has this name.
    case valueNotFound(property: String, value: String)
}

/// The roles and styles of a project, read for editing.
public struct RoleStudio: Equatable, Sendable {
    /// Where the value of a property comes from.
    public enum Origin: Equatable, Sendable {
        /// No style in the chain sets the property; the document profile's default applies.
        case profile
        /// The named style sets it.
        case style(String)
        /// The named style removes it, so the profile's default applies.
        case removed(by: String)
    }

    public struct Value: Equatable, Sendable {
        /// The token path or resource selector, if one applies.
        public var value: String?
        public var origin: Origin

        public init(value: String?, origin: Origin) {
            self.value = value
            self.origin = origin
        }
    }

    public private(set) var sheet: StyleSheetDocument
    private let tokens: StudioTokens
    private let fonts: [String]
    private let paints: [String]
    private let borders: [String]
    private let palettes: [String]

    /// Reads the style document. Throws when it does not have the style sheet's shape.
    public init(_ sources: StyleProjectSources) throws {
        sheet = try JSONDecoder().decode(StyleSheetDocument.self, from: JSONEncoder().encode(sources.styles))
        tokens = StudioTokens(sources)
        func names(_ members: String...) -> [String] {
            Set(members.flatMap { (sources.resources[$0]?.objectValue ?? [:]).keys }).sorted()
        }
        fonts = names("fonts", "families")
        paints = names("paints", "fills")
        borders = names("borders")
        palettes = names("palettes")
    }

    /// The roles a style can be assigned to: all but paper.
    public static let roles = DocumentStyleRole.allCases.filter { $0 != .paper }

    /// The style names in order.
    public var styles: [String] { sheet.styles.keys.sorted() }

    /// The style assigned to a role.
    public func style(for role: DocumentStyleRole) -> String? { sheet.assignments[role.rawValue] }

    /// A style and the styles it inherits from, nearest first. Stops at a missing style or a cycle,
    /// which the compile reports.
    public func chain(_ style: String) -> [String] {
        var result: [String] = []
        var current: String? = style
        while let name = current, let definition = sheet.styles[name], !result.contains(name) {
            result.append(name)
            current = definition.inherits
        }
        return result
    }

    /// The roles a change to the style can reach, directly or through inheritance.
    public func roles(using style: String) -> [DocumentStyleRole] {
        Self.roles.filter { self.style(for: $0).map { chain($0).contains(style) } ?? false }
    }

    /// The styles that name this one as their parent.
    public func children(of style: String) -> [String] {
        sheet.styles.filter { $0.value.inherits == style }.keys.sorted()
    }

    /// The styles no role is assigned to and no style inherits from.
    public var unusedStyles: [String] {
        let assigned = Set(sheet.assignments.values)
        return styles.filter { !assigned.contains($0) && children(of: $0).isEmpty }
    }

    /// Whether the role's style serves nothing else, so an edit to it stays with the role.
    public func ownsStyle(_ role: DocumentStyleRole) -> Bool {
        guard let name = style(for: role), sheet.styles[name] != nil else { return false }
        return children(of: name).isEmpty && sheet.assignments.filter { $0.value == name }.count == 1
    }

    /// The properties the role accepts, in studio order.
    public static func properties(for role: DocumentStyleRole) -> [StyleStudioProperty] {
        StyleStudioProperty.allCases.filter {
            // A diagram part has one line, not four sides.
            role.properties.contains($0.roleProperty)
                && !(role.isDiagramPart && [.borderTop, .borderEnd, .borderBottom, .borderStart].contains($0))
        }
    }

    /// What the style itself says about a property, without its parents.
    public func field(_ property: StyleStudioProperty, of style: String) -> StyleField<String> {
        sheet.styles[style].map(property.field) ?? .inherit
    }

    /// The value a style gives a property along its chain. `nil` stands for no style.
    public func value(_ property: StyleStudioProperty, of style: String?) -> Value {
        for name in style.map(chain) ?? [] {
            switch field(property, of: name) {
            case .inherit: continue
            case .remove: return Value(value: nil, origin: .removed(by: name))
            case .value(let value): return Value(value: value, origin: .style(name))
            }
        }
        return Value(value: nil, origin: .profile)
    }

    /// The value the property would have without the style's own entry.
    public func inheritedValue(_ property: StyleStudioProperty, of style: String) -> Value {
        // A cycle that leads back to the style ends there.
        let parents = chain(style).dropFirst()
        return value(property, of: parents.first)
    }

    /// The tokens, resource bindings or keywords a property can have, for a role only those that fit it.
    public func candidates(for property: StyleStudioProperty, role: DocumentStyleRole? = nil) -> [String] {
        if property == .marker, let role {
            return StyleMarkerKind.allCases.filter { $0.isAllowed(for: role) }.map(\.rawValue)
        }
        if let keywords = property.keywords { return keywords }
        switch property {
        case .font: return fonts
        case .surface: return paints
        case .palette: return palettes
        case .border, .borderTop, .borderEnd, .borderBottom, .borderStart:
            return borders + tokens.tokens.filter { $0.kind == .border }.map(\.id)
        default: return tokens.tokens.filter { $0.kind == property.tokenKind }.map(\.id)
        }
    }

    /// The theme resource name to record for a token path or selector that has none: the path without
    /// its group, made unique. It is written to `resourceNames`, so a later rename of the token does
    /// not change the resource ID.
    func proposedResourceName(for key: String) -> String {
        let parts = key.split(separator: ".").map(String.init)
        let taken = Set(sheet.resourceNames.values)
        // A typography token `x` also makes the resource `x-leading`, a border token `x-border`.
        func free(_ name: String) -> Bool {
            !taken.contains(name) && ["-leading", "-border"].allSatisfy { suffix in
                !taken.contains(name + suffix)
                    && !(name.hasSuffix(suffix) && taken.contains(String(name.dropLast(suffix.count))))
            }
        }
        let long = Self.slug(parts.joined(separator: "-"))
        let short = parts.count > 1 ? Self.slug(parts.dropFirst().joined(separator: "-")) : long
        for name in [short, long] where free(name) { return name }
        return Self.numbered(long, where: free)
    }

    /// A free style name for a role's own style, such as `heading-2`.
    func proposedStyleName(for role: DocumentStyleRole) -> String {
        let name = Self.slug(role.rawValue)
        return sheet.styles[name] == nil ? name : Self.numbered(name) { sheet.styles[$0] == nil }
    }

    private static func numbered(_ name: String, where free: (String) -> Bool) -> String {
        var number = 2
        while !free("\(name)-\(number)") { number += 1 }
        return "\(name)-\(number)"
    }

    private static func slug(_ text: String) -> String {
        // The theme allows lowercase ASCII in resource IDs and at most 85 characters with prefix and suffix.
        String(text.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }.prefix(60))
    }
}

extension StyleProjectDraft {
    /// The role and style view of the current sources.
    public func roleStudio() throws -> RoleStudio { try RoleStudio(sources) }

    /// Assigns a style to a role, or takes the assignment away with `nil`. The style itself stays.
    public mutating func assignStyle(_ style: String?, to role: DocumentStyleRole) throws {
        let studio = try roleStudio()
        try Self.requireAssignable(role)
        if let style { try studio.require(style) }
        try editStyles { try $0.setAssignment(style, role) }
    }

    /// Adds a style that sets nothing itself.
    public mutating func createStyle(_ name: String, inherits parent: String? = nil) throws {
        let studio = try roleStudio()
        guard !name.isEmpty, name == name.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw StyleAssignmentError.invalidStyleName(name)
        }
        guard studio.sheet.styles[name] == nil else { throw StyleAssignmentError.styleExists(name) }
        if let parent { try studio.require(parent) }
        try editStyles { try $0.addStyle(name, inherits: parent) }
    }

    /// Gives the role a new style of its own that inherits from the one it had, and returns its name.
    @discardableResult
    public mutating func createStyle(for role: DocumentStyleRole) throws -> String {
        let studio = try roleStudio()
        try Self.requireAssignable(role)
        let parent = studio.style(for: role)
        if let parent { try studio.require(parent) }
        let name = studio.proposedStyleName(for: role)
        try editStyles {
            try $0.addStyle(name, inherits: parent)
            try $0.setAssignment(name, role)
        }
        return name
    }

    /// Changes the style another one inherits from.
    public mutating func setStyleParent(_ style: String, to parent: String?) throws {
        let studio = try roleStudio()
        try studio.require(style)
        if let parent {
            try studio.require(parent)
            guard !studio.chain(parent).contains(style) else { throw StyleAssignmentError.styleCycle(style) }
        }
        try editStyles { try $0.setStyleMember(style, "inherits", parent.map(JSONValue.string)) }
    }

    /// Removes a style nothing uses.
    public mutating func removeStyle(_ style: String) throws {
        let studio = try roleStudio()
        try studio.require(style)
        guard studio.unusedStyles.contains(style) else { throw StyleAssignmentError.styleInUse(style) }
        try editStyles {
            var styles = $0["styles"]?.objectValue ?? [:]
            styles[style] = nil
            try $0.set(["styles"], to: .object(styles))
        }
    }

    /// Sets, removes or resets a property of a style, for every role that uses it. `.inherit` drops the
    /// style's own entry; `.remove` stops the inheritance and leaves the profile's default.
    public mutating func setStyleProperty(_ property: StyleStudioProperty, of style: String,
                                          to field: StyleField<String>) throws {
        let studio = try roleStudio()
        try studio.require(style)
        try studio.require(field, for: property)
        try editStyles { try $0.setField(field, property, of: style, studio: studio) }
    }

    /// Sets, removes or resets a property for one role only. When the role shares its style, it first
    /// gets its own style that inherits from the shared one; both changes are one undo step.
    public mutating func setRoleProperty(_ property: StyleStudioProperty, for role: DocumentStyleRole,
                                         to field: StyleField<String>) throws {
        let studio = try roleStudio()
        try Self.requireAssignable(role)
        guard role.properties.contains(property.roleProperty) else {
            throw StyleAssignmentError.propertyNotAllowed(property: property.rawValue, role: role.rawValue)
        }
        try studio.require(field, for: property)
        let current = studio.style(for: role)
        if let current { try studio.require(current) }
        if let current, studio.ownsStyle(role) {
            try editStyles { try $0.setField(field, property, of: current, studio: studio) }
            return
        }
        // A new style inherits everything already.
        guard field != .inherit else { return }
        let name = studio.proposedStyleName(for: role)
        try editStyles {
            try $0.addStyle(name, inherits: current)
            try $0.setAssignment(name, role)
            try $0.setField(field, property, of: name, studio: studio)
        }
    }

    /// Sets the color token of the page. The theme calls the page color `paper`, so the name moves to
    /// the new token and the old one gets a name of its own.
    public mutating func setPaperColor(_ token: TokenPath) throws {
        let studio = try roleStudio()
        try studio.require(.value(token.description), for: .foreground)
        try editStyles {
            try $0.set(["paper", "background"], to: .string(token.description))
            var names = $0["resourceNames"]?.objectValue ?? [:]
            for (key, name) in names where name == .string("paper") && key != token.description {
                names[key] = .string(studio.proposedResourceName(for: key))
            }
            names[token.description] = .string("paper")
            try $0.set(["resourceNames"], to: .object(names))
        }
    }

    private static func requireAssignable(_ role: DocumentStyleRole) throws {
        guard role != .paper else { throw StyleAssignmentError.roleReserved(role.rawValue) }
    }
}

extension RoleStudio {
    fileprivate func require(_ style: String) throws {
        guard sheet.styles[style] != nil else { throw StyleAssignmentError.styleNotFound(style) }
    }

    fileprivate func require(_ field: StyleField<String>, for property: StyleStudioProperty) throws {
        guard case .value(let value) = field else { return }
        guard candidates(for: property).contains(value) else {
            throw StyleAssignmentError.valueNotFound(property: property.rawValue, value: value)
        }
    }
}

/// Edits on the raw style document. Members the studio does not know stay as they are.
extension JSONValue {
    fileprivate mutating func setAssignment(_ style: String?, _ role: DocumentStyleRole) throws {
        var assignments = self["assignments"]?.objectValue ?? [:]
        assignments[role.rawValue] = style.map(JSONValue.string)
        try set(["assignments"], to: .object(assignments))
    }

    fileprivate mutating func addStyle(_ name: String, inherits parent: String?) throws {
        try set(["styles", name], to: .object(parent.map { ["inherits": .string($0)] } ?? [:]))
    }

    fileprivate mutating func setStyleMember(_ style: String, _ member: String, _ value: JSONValue?) throws {
        var members = self["styles"]?[style]?.objectValue ?? [:]
        members[member] = value
        try set(["styles", style], to: .object(members))
    }

    fileprivate mutating func setField(_ field: StyleField<String>, _ property: StyleStudioProperty, of style: String,
                                       studio: RoleStudio) throws {
        switch field {
        case .inherit: try setStyleMember(style, property.rawValue, nil)
        case .remove: try setStyleMember(style, property.rawValue, .some(.null))
        case .value(let value):
            try setStyleMember(style, property.rawValue, .string(value))
            if property.keywords == nil { try nameResource(value, studio: studio) }
            if property.isExtended { try set(["format"], to: .string(StyleSheetDocument.extendedFormat)) }
        }
    }

    fileprivate mutating func nameResource(_ key: String, studio: RoleStudio) throws {
        guard self["resourceNames"]?[key] == nil else { return }
        try set(["resourceNames", key], to: .string(studio.proposedResourceName(for: key)))
    }
}
