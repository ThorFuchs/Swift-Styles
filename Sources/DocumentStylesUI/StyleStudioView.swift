#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import SwiftUI

/// A Style Studio window: one document's style with its uses, styles, colors, palettes, scale, surfaces and fonts.
///
/// The sidebar picks the part to edit, the inspector shows light and dark side by side with the
/// diagnostics. Apply writes either for this document only or for every document that uses the
/// style; Cancel drops the window's edits. Open one view per window, each with its own model.
public struct StyleStudioView: View {
    @Bindable private var model: StyleStudioModel
    private let fonts: FontSessionModel
    @State private var showInspector = true
    @State private var confirmCancel = false

    #if os(macOS)
    @State private var visibleColumns = NavigationSplitViewVisibility.all
    /// Whether the window is too narrow for the sidebar, the editor and the preview side by side.
    @State private var isNarrow = false
    private nonisolated static let wideWindow: CGFloat = 1020
    #endif

    public init(model: StyleStudioModel, fonts: FontSessionModel) {
        self.model = model
        self.fonts = fonts
    }

    public var body: some View {
        #if os(macOS)
        // A narrow window starts without the preview. There the preview takes the place of the sidebar.
        columns
            .frame(minWidth: 760, maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: Bool.self) { $0.size.width < Self.wideWindow } action: { narrow in
                isNarrow = narrow
                showInspector = !narrow
                visibleColumns = .all
            }
            .onChange(of: visibleColumns) { _, columns in
                if isNarrow, columns != .detailOnly { showInspector = false }
            }
        #else
        columns
        #endif
    }

    /// A style file is used by nobody the studio knows, so it has no list of uses.
    private var sections: [StyleStudioSection] {
        StyleStudioSection.allCases.filter { model.styles == nil || $0 != .usages }
    }

    private var title: String {
        model.styles == nil ? "\(model.session.project) — \(model.document)" : model.session.project
    }

    /// The preview is part of the editor's column on macOS. As an inspector it made the window's content wider than
    /// the window instead of taking room from the editor.
    private var columns: some View {
        #if os(macOS)
        NavigationSplitView(columnVisibility: $visibleColumns) {
            sidebar
        } detail: {
            HStack(spacing: 0) {
                editor
                if showInspector {
                    Divider()
                    StyleStudioPreviewPane(model: model).frame(width: 280)
                }
            }
            .navigationTitle(title)
        }
        .toolbar { toolbar }
        .confirmationDialog("Discard the edits of this window?", isPresented: $confirmCancel) {
            cancelButtons
        } message: {
            Text("The saved style stays as it is.")
        }
        #else
        NavigationSplitView {
            sidebar
        } detail: {
            editor.navigationTitle(title)
        }
        .inspector(isPresented: $showInspector) {
            StyleStudioPreviewPane(model: model)
                .inspectorColumnWidth(min: 260, ideal: 280, max: 420)
        }
        .toolbar { toolbar }
        .confirmationDialog("Discard the edits of this window?", isPresented: $confirmCancel) {
            cancelButtons
        } message: {
            Text("The saved style stays as it is.")
        }
        #endif
    }

    @ViewBuilder private var cancelButtons: some View {
        Button("Discard Changes", role: .destructive) { model.cancel() }
        Button("Continue Editing", role: .cancel) {}
    }

    private func togglePreview() {
        showInspector.toggle()
        #if os(macOS)
        if isNarrow { visibleColumns = showInspector ? .detailOnly : .all }
        #endif
    }

    private var sidebar: some View {
        List(sections, selection: sectionBinding) { section in
            Label(section.title, systemImage: section.systemImage)
                .tag(section)
                .accessibilityIdentifier("style-studio.section.\(section.rawValue)")
        }
        .navigationTitle(model.session.project)
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
        #endif
    }

    private var editor: some View {
        VStack(spacing: 0) {
            if let message = model.message {
                StyleStudioBanner(text: message)
            }
            detail
                // The width comes from the column, however wide the content would like to be.
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var sectionBinding: Binding<StyleStudioSection?> {
        Binding(get: { model.section }, set: { if let value = $0 { model.section = value } })
    }

    @ViewBuilder private var detail: some View {
        switch model.section {
        case .usages: StyleStudioUsagesPane(model: model)
        case .styles: RoleStudioPane(model: model)
        case .colors: ColorStudioPane(model: model)
        case .palettes: PaletteStudioPane(model: model)
        case .scale: ScaleStudioPane(model: model)
        case .surfaces: SurfaceStudioPane(model: model)
        case .fonts: FontStudioView(fonts: fonts, style: model)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)
                .help("Undo the last edit of this window")
                .accessibilityIdentifier("style-studio.undo")
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
                .help("Redo the last undone edit of this window")
                .accessibilityIdentifier("style-studio.redo")
        }
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { if model.hasChanges { confirmCancel = true } }
                .keyboardShortcut(.cancelAction)
                .disabled(!model.hasChanges)
                .help("Drop the edits of this window")
                .accessibilityIdentifier("style-studio.cancel")
        }
        ToolbarItemGroup(placement: .confirmationAction) {
            Picker("Preview Mode", selection: $model.previewMode) {
                Text("Light").tag(ThemeMode.light)
                Text("Dark").tag(ThemeMode.dark)
            }
            .pickerStyle(.segmented)
            .help("The mode the color editors start with")
            .accessibilityIdentifier("style-studio.mode")
            if model.styles != nil {
                Button("Save") { model.apply(.allUsages) }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!model.canApply)
                    .help("Save \(model.session.project)")
                    .accessibilityIdentifier("style-studio.save")
            } else {
                Button("Only Here") { model.apply(.onlyHere) }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(!model.canApply)
                    .help(model.otherUsages.isEmpty
                          ? "Apply to this document"
                          : "Apply to \(model.document) only; the other uses keep the saved style")
                    .accessibilityIdentifier("style-studio.apply-only-here")
                Button("All Uses") { model.apply(.allUsages) }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!model.canApply)
                    .help("Apply to every document that uses \(model.session.project): \(model.session.usages.joined(separator: ", "))")
                    .accessibilityIdentifier("style-studio.apply-all")
            }
            Button("Preview", systemImage: "sidebar.right") { togglePreview() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Show or hide the preview of both modes")
                .accessibilityIdentifier("style-studio.toggle-preview")
        }
    }
}

struct StyleStudioBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.yellow.opacity(0.18))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("style-studio.message")
    }
}

/// Where the style is used and what each apply would change.
struct StyleStudioUsagesPane: View {
    let model: StyleStudioModel

    var body: some View {
        Form {
            Section("This Window") {
                LabeledContent("Document", value: model.document)
                LabeledContent("Style", value: model.session.project)
                LabeledContent("Opened at revision", value: "\(model.session.draft.baseRevision)")
            }
            Section("Uses") {
                ForEach(model.session.usages, id: \.self) { document in
                    Label(document, systemImage: document == model.document ? "doc.fill" : "doc")
                        .accessibilityLabel(document == model.document ? "\(document), this document" : document)
                }
            }
            Section("Apply") {
                Text(model.otherUsages.isEmpty
                     ? "Only this document uses the style. Both choices save it in place."
                     : "Only Here gives \(model.document) its own copy. All Uses changes \(model.session.usages.count) documents.")
                    .foregroundStyle(.secondary)
                if let result = model.lastResult {
                    LabeledContent("Last applied", value: "\(result.project) revision \(result.revision)")
                        .accessibilityIdentifier("style-studio.last-result")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Light and dark at once, with the diagnostics that block apply.
struct StyleStudioPreviewPane: View {
    let model: StyleStudioModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let compiled = model.preview.compiled {
                ForEach(ThemeMode.allCases, id: \.self) { mode in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mode == .light ? "Light" : "Dark").font(.caption.weight(.semibold))
                        ThemePreview(theme: compiled.theme, mode: mode, zoom: 0.8)
                            .frame(minHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(mode == .light ? "Light preview" : "Dark preview")
                    }
                }
            } else {
                ContentUnavailableView("No Preview", systemImage: "eye.slash",
                                       description: Text("Fix the errors below to see both modes."))
            }
            StyleStudioDiagnosticsList(diagnostics: model.preview.diagnostics)
        }
        .padding(10)
    }
}

struct StyleStudioDiagnosticsList: View {
    let diagnostics: [StyleDiagnostic]

    /// Errors and warnings, each once. A missing font is reported for the font and for the style that uses it;
    /// the second also says what is shown instead.
    private var shown: [StyleDiagnostic] {
        let fallbacks = diagnostics.filter { $0.code == ThemeIssue.fontFallback.rawValue }.map(\.detail)
        var seen = Set<String>()
        return diagnostics.filter { diagnostic in
            guard diagnostic.severity != .note else { return false }
            if isMissingFont(diagnostic), fallbacks.contains(where: { $0.hasPrefix("\(diagnostic.subject) ") }) { return false }
            let isFallback = diagnostic.code == ThemeIssue.fontFallback.rawValue
            return seen.insert(isFallback ? diagnostic.detail : "\(diagnostic.subject): \(diagnostic.detail)").inserted
        }
    }

    private func isMissingFont(_ diagnostic: StyleDiagnostic) -> Bool { diagnostic.code == "font-family-unavailable" }

    private func text(_ diagnostic: StyleDiagnostic) -> String {
        isMissingFont(diagnostic) ? "\(diagnostic.subject): \(diagnostic.detail)" : diagnostic.detail
    }

    var body: some View {
        let shown = shown
        if shown.isEmpty {
            Label("Ready to apply", systemImage: "checkmark.circle")
                .foregroundStyle(.green)
                .accessibilityIdentifier("style-studio.diagnostics")
        } else {
            List(shown, id: \.self) { diagnostic in
                Label(text(diagnostic), systemImage: diagnostic.severity == .error ? "xmark.octagon" : "exclamationmark.triangle")
                    .help(diagnostic.description)
                    .accessibilityLabel("\(diagnostic.severity == .error ? "Error" : "Warning"): \(diagnostic.subject), \(diagnostic.detail)")
            }
            .frame(minHeight: 80, maxHeight: 200)
            .accessibilityIdentifier("style-studio.diagnostics")
        }
    }
}
#endif
