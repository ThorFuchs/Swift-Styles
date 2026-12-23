import Foundation

/// The edits a theme editor makes. Each one keeps the theme valid or
/// throws and leaves it unchanged, so an editor can bind controls to them
/// directly. Only personal themes can be edited; a built-in theme is
/// customized into a copy first (`customizedCopy(name:)`).
extension StyleTheme {
    /// The roles an editor offers, in document order.
    public static let editableRoles: [DocumentStyleRole] = [
        .paper, .body, .paragraph, .h1, .h2, .h3, .h4, .h5, .h6, .link, .strong, .emphasis, .quote, .code,
        .tableHeader, .unorderedList, .orderedList, .listItem, .unorderedMarker, .orderedMarker,
    ]

    /// The scale steps of a kind, such as the type sizes.
    public func scales(of kind: ThemeScaleKind) -> [ThemeScale] {
        scales.filter { $0.kind == kind }
    }

    /// Applies `change` to a copy and keeps it only if the result is valid.
    private mutating func edit(_ change: (inout StyleTheme) throws -> Void) throws {
        guard origin == .personal else { throw StyleThemeError.invalidIdentity }
        var next = self
        try change(&next)
        self = try next.validated()
    }

    /// Renames the theme.
    public mutating func rename(_ name: String) throws {
        try edit { $0.name = name }
    }

    /// Sets the theme's description.
    public mutating func setSummary(_ summary: String) throws {
        try edit { $0.summary = summary }
    }

    /// Sets a color in one mode. A color that followed another one takes
    /// that color's values first, so the other mode keeps its look.
    public mutating func setColor(_ id: String, mode: ThemeMode, hex: String) throws {
        let value = try ThemeHex.normalized(hex)
        let current = (light: color(id, mode: .light), dark: color(id, mode: .dark))
        try edit { theme in
            guard let index = theme.colors.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            if theme.colors[index].alias != nil {
                theme.colors[index].alias = nil
                theme.colors[index].light = current.light ?? value
                theme.colors[index].dark = current.dark ?? value
            }
            if mode == .light {
                theme.colors[index].light = value
            } else {
                theme.colors[index].dark = value
            }
        }
    }

    /// Makes a color follow another one, or, with `nil`, keeps its current
    /// values as its own. Refuses an alias that would form a circle.
    public mutating func setAlias(_ id: String, to target: String?) throws {
        let current = (light: color(id, mode: .light), dark: color(id, mode: .dark))
        try edit { theme in
            guard let index = theme.colors.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            if let target {
                theme.colors[index].alias = target
                theme.colors[index].light = ""
                theme.colors[index].dark = ""
            } else if theme.colors[index].alias != nil {
                guard let light = current.light, let dark = current.dark else {
                    throw StyleThemeError.missingReference(id)
                }
                theme.colors[index].alias = nil
                theme.colors[index].light = light
                theme.colors[index].dark = dark
            }
        }
    }

    /// Sets the family of a font and the kind of font to use when it's
    /// missing.
    public mutating func setFont(_ id: String, family: String, fallback: GenericFontFamily) throws {
        let family = family.trimmingCharacters(in: .whitespacesAndNewlines)
        try edit { theme in
            guard let index = theme.fonts.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            theme.fonts[index].family = family
            theme.fonts[index].fallback = fallback.rawValue
        }
    }

    /// Sets the value of a scale step, in its own unit or a new one.
    public mutating func setScale(_ id: String, value: Double, unit: ThemeScaleUnit? = nil) throws {
        try edit { theme in
            guard let index = theme.scales.firstIndex(where: { $0.id == id }) else {
                throw StyleThemeError.missingReference(id)
            }
            let unit = unit ?? theme.scales[index].unit
            guard theme.scales[index].kind.accepts(value, unit: unit) else {
                throw StyleThemeError.invalidResource(id)
            }
            theme.scales[index].value = value
            theme.scales[index].sourceUnit = unit
        }
    }

    /// Changes the style of a role. Empty overrides are dropped, and a role
    /// of format 3 that sets nothing is removed again.
    public mutating func updateStyle(_ role: DocumentStyleRole, _ change: (inout ThemeRoleStyle) -> Void) throws {
        try edit { theme in
            let index = theme.styles.firstIndex { $0.role == role }
            var next = index.map { theme.styles[$0] } ?? ThemeRoleStyle(role: role)
            change(&next)
            next.role = role
            if next.text?.properties.isEmpty == true { next.text = nil }
            if next.layout?.properties.isEmpty == true { next.layout = nil }
            if next.box?.properties.isEmpty == true { next.box = nil }
            if role.requiresFormat3 && next.explicitProperties.isEmpty {
                if let index { theme.styles.remove(at: index) }
                return
            }
            theme.formatVersion = max(theme.formatVersion, next.requiredFormatVersion)
            if let index {
                theme.styles[index] = next
            } else {
                theme.styles.append(next)
            }
        }
    }
}
