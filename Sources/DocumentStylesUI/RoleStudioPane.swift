#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import SwiftUI

/// Which style each document role uses, and where every property of it comes from.
///
/// A change goes to the selected role only, or to its style and so to every role that uses it.
/// The choice appears when the style is shared; the role alone is the default.
struct RoleStudioPane: View {
    let model: StyleStudioModel
    @State private var selection: DocumentStyleRole? = .body

    var body: some View {
        if let studio = model.roles {
            HStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(RoleGroup.all) { group in
                        Section(group.title) {
                            ForEach(group.roles) { role in
                                RoleRow(role: role, style: role == .paper ? studio.sheet.paper.background.description
                                                                          : studio.style(for: role))
                                    .tag(role)
                            }
                        }
                    }
                }
                .frame(width: 230)
                .accessibilityLabel("Document roles")
                Divider()
                if let role = selection {
                    if role == .paper {
                        PaperEditor(model: model, studio: studio)
                    } else {
                        RoleEditor(model: model, studio: studio, role: role).id(role)
                    }
                } else {
                    ContentUnavailableView("Select a Role", systemImage: "textformat.alt")
                }
            }
        } else {
            ContentUnavailableView("No Styles", systemImage: "textformat.alt",
                                   description: Text("The style document can't be read."))
        }
    }
}

/// The roles in reading order. A role that fits no group is listed under Other, so none is missing.
private struct RoleGroup: Identifiable {
    let title: String
    let roles: [DocumentStyleRole]
    var id: String { title }

    static let all: [RoleGroup] = {
        let named: [(String, (DocumentStyleRole) -> Bool)] = [
            ("Page and Text", { [.paper, .body, .paragraph, .quote, .link, .strong, .emphasis, .strikethrough,
                                 .thematicBreak].contains($0) }),
            ("Headings", { $0.isHeading }),
            ("Title and Contents", { $0.isTitleBlock || $0.isContents }),
            ("Lists", { $0.rawValue.hasPrefix("list.") }),
            ("Tables", { $0.rawValue.hasPrefix("table") }),
            ("Code and Math", { [.code, .inlineCode, .inlineMath, .displayMath].contains($0) || $0.isCodeToken }),
            ("Figures and Notes", { [.image, .diagram, .figureCaption, .footnote, .footnoteReference].contains($0) }),
            ("Diagram Parts", { $0.isDiagramPart }),
            ("Alerts", { $0.isAlert }),
        ]
        var rest = DocumentStyleRole.allCases
        var groups: [RoleGroup] = []
        for (title, belongs) in named {
            groups.append(RoleGroup(title: title, roles: rest.filter(belongs)))
            rest.removeAll(where: belongs)
        }
        if !rest.isEmpty { groups.append(RoleGroup(title: "Other", roles: rest)) }
        return groups
    }()
}

private struct RoleRow: View {
    let role: DocumentStyleRole
    let style: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(role.title)
            Text(style ?? "Default").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(role.title), \(style.map { "style \($0)" } ?? "default style")")
    }
}

/// The page is no style: it has one color token.
private struct PaperEditor: View {
    let model: StyleStudioModel
    let studio: RoleStudio

    var body: some View {
        let current = studio.sheet.paper.background
        Form {
            Section("Page") {
                Picker("Page Color", selection: Binding(
                    get: { current.description },
                    set: { value in model.edit { try $0.setPaperColor(TokenPath(value)) } }
                )) {
                    let candidates = studio.candidates(for: .foreground)
                    ForEach(candidates, id: \.self) { Text($0).tag($0) }
                    if !candidates.contains(current.description) {
                        Text("\(current.description) (missing)").tag(current.description)
                    }
                }
                .accessibilityLabel("Page Color")
                .accessibilityValue(current.description)
                .accessibilityIdentifier("role.paper")
            }
        }
        .formStyle(.grouped)
    }
}

private struct RoleEditor: View {
    enum Scope: Hashable { case role, style }

    let model: StyleStudioModel
    let studio: RoleStudio
    let role: DocumentStyleRole
    @State private var scope = Scope.role

    var body: some View {
        let style = studio.style(for: role)
        let shared = style != nil && !studio.ownsStyle(role)
        Form {
            Section {
                Picker("Style", selection: assignment) {
                    Text("Default").tag(String?.none)
                    ForEach(studio.styles, id: \.self) { Text($0).tag(Optional($0)) }
                    if let style, !studio.styles.contains(style) {
                        Text("\(style) (missing)").tag(Optional(style))
                    }
                }
                .accessibilityLabel("Style of \(role.title)")
                .accessibilityValue(style ?? "Default")
                .accessibilityIdentifier("role.style")
                if let style, studio.styles.contains(style) {
                    Picker("Based On", selection: parent(of: style)) {
                        Text("None").tag(String?.none)
                        ForEach(studio.styles.filter { !studio.chain($0).contains(style) }, id: \.self) {
                            Text($0).tag(Optional($0))
                        }
                        if let missing = studio.sheet.styles[style]?.inherits,
                           !studio.styles.contains(missing) || studio.chain(missing).contains(style) {
                            Text("\(missing) (invalid)").tag(Optional(missing))
                        }
                    }
                    .accessibilityLabel("\(style) is based on")
                    .accessibilityValue(studio.sheet.styles[style]?.inherits ?? "None")
                    .accessibilityIdentifier("role.parent")
                    LabeledContent("Used by", value: studio.roles(using: style).map(\.title).joined(separator: ", "))
                }
                Button("New Style for \(role.title)") { model.edit { try $0.createStyle(for: role) } }
                    .help("Creates a style based on the current one and assigns it to this role only")
                    .accessibilityIdentifier("role.new-style")
            } header: {
                Text(role.title)
            } footer: {
                if let style, shared { Text("Based On changes \(style) for every role that uses it.") }
            }
            Section {
                if let style, shared {
                    Picker("Change", selection: $scope) {
                        Text("Only \(role.title)").tag(Scope.role)
                        Text("Every use of \(style)").tag(Scope.style)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Change")
                    .accessibilityIdentifier("role.scope")
                }
                ForEach(RoleStudio.properties(for: role)) { property in
                    PropertyRow(model: model, studio: studio, role: role, property: property,
                                scope: shared ? scope : .role)
                }
            } header: {
                Text("Properties")
            } footer: {
                if shared, scope == .role {
                    Text("The first change gives \(role.title) its own style based on \(style ?? "").")
                }
            }
            if !studio.unusedStyles.isEmpty {
                Section("Unused Styles") {
                    ForEach(studio.unusedStyles, id: \.self) { name in
                        LabeledContent(name) {
                            Button("Remove") { model.edit { try $0.removeStyle(name) } }
                                .accessibilityLabel("Remove style \(name)")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var assignment: Binding<String?> {
        Binding(get: { studio.style(for: role) }, set: { value in model.edit { try $0.assignStyle(value, to: role) } })
    }

    private func parent(of style: String) -> Binding<String?> {
        Binding(get: { studio.sheet.styles[style]?.inherits },
                set: { value in model.edit { try $0.setStyleParent(style, to: value) } })
    }
}

/// One property: inherited, removed or set to a token or resource binding.
private struct PropertyRow: View {
    enum Choice: Hashable {
        case inherit, remove
        case value(String)

        init(_ field: StyleField<String>) {
            switch field {
            case .inherit: self = .inherit
            case .remove: self = .remove
            case .value(let value): self = .value(value)
            }
        }

        var field: StyleField<String> {
            switch self {
            case .inherit: .inherit
            case .remove: .remove
            case .value(let value): .value(value)
            }
        }
    }

    let model: StyleStudioModel
    let studio: RoleStudio
    let role: DocumentStyleRole
    let property: StyleStudioProperty
    let scope: RoleEditor.Scope

    /// The style the edit goes to, or `nil` when the role gets a new one first.
    private var target: String? {
        scope == .style || studio.ownsStyle(role) ? studio.style(for: role) : nil
    }

    var body: some View {
        let choice = target.map { Choice(studio.field(property, of: $0)) } ?? .inherit
        let inherited = target.map { studio.inheritedValue(property, of: $0) }
            ?? studio.value(property, of: studio.style(for: role))
        let candidates = studio.candidates(for: property, role: role)
        Picker(selection: Binding(get: { choice }, set: { commit($0.field) })) {
            Text("Inherit: \(describe(inherited))").tag(Choice.inherit)
            Text("Default").tag(Choice.remove)
            Divider()
            ForEach(candidates, id: \.self) { Text($0).tag(Choice.value($0)) }
            if case .value(let value) = choice, !candidates.contains(value) {
                Text("\(value) (missing)").tag(choice)
            }
        } label: {
            Text(property.title)
        }
        .accessibilityLabel(property.title)
        .accessibilityValue(accessibilityValue(choice, inherited))
        .accessibilityIdentifier("role.\(property.rawValue)")
    }

    private func commit(_ field: StyleField<String>) {
        if scope == .style, let style = studio.style(for: role) {
            model.edit { try $0.setStyleProperty(property, of: style, to: field) }
        } else {
            model.edit { try $0.setRoleProperty(property, for: role, to: field) }
        }
    }

    private func describe(_ value: RoleStudio.Value) -> String {
        switch value.origin {
        case .profile: "default"
        case .style(let name): "\(value.value ?? "") from \(name)"
        case .removed(let name): "default, removed by \(name)"
        }
    }

    private func accessibilityValue(_ choice: Choice, _ inherited: RoleStudio.Value) -> String {
        switch choice {
        case .inherit: "Inherited: \(describe(inherited))"
        case .remove: "Default"
        case .value(let value): value
        }
    }
}
#endif
