// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import DocumentStyles
import DocumentStyleTokens
import SwiftUI
import UniformTypeIdentifiers

/// A sheet that exports a style: the format, its colors and page style, what the format shows differently, and
/// where to save it.
///
/// ```swift
/// .sheet(isPresented: $exporting) { StyleExportView(style: style) }
/// ```
public struct StyleExportView: View {
    private let style: StyleDocument
    @Environment(\.dismiss) private var dismiss
    @State private var settings: Settings
    @State private var export: StyleExport?
    @State private var problem: String?
    @State private var file: StyleExportDocument?

    struct Settings: Equatable, Sendable {
        var format: StyleExportFormat
        var mode = ThemeMode.light
        var pageStyle: UUID?
    }

    public init(style: StyleDocument, format: StyleExportFormat = .word) {
        self.style = style
        _settings = State(initialValue: Settings(format: format, pageStyle: style.defaultPageStyle))
    }

    private var hasPages: Bool { ![.styleDocument, .designTokens].contains(settings.format) }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Format", selection: $settings.format) {
                        ForEach(StyleExportFormat.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("style-export.format")
                    if settings.format.hasOneMode {
                        Picker("Colors", selection: $settings.mode) {
                            Text("Light").tag(ThemeMode.light)
                            Text("Dark").tag(ThemeMode.dark)
                        }
                        .accessibilityIdentifier("style-export.mode")
                    }
                    if hasPages {
                        Picker("Page Style", selection: $settings.pageStyle) {
                            Text("None").tag(UUID?.none)
                            ForEach(pageStyles) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .accessibilityIdentifier("style-export.page-style")
                    }
                }
                if let problem {
                    Section { Label(problem, systemImage: "exclamationmark.triangle") }
                        .accessibilityIdentifier("style-export.problem")
                }
                if let export {
                    findings(export)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Export “\(style.name)”")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Export…") { prepare() }
                        .disabled(export == nil)
                        .accessibilityIdentifier("style-export.export")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
        .task(id: settings) { await update() }
        .fileExporter(
            isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }), document: file,
            contentType: file?.contentType ?? .data, defaultFilename: file?.name
        ) { result in
            switch result {
            case .success: dismiss()
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    /// The page styles of the style, then the built-in ones.
    private var pageStyles: [PageStyle] {
        style.pageStyles + BuiltinPageStyles.all.filter { builtin in !style.pageStyles.contains { $0.id == builtin.id } }
    }

    @ViewBuilder
    private func findings(_ export: StyleExport) -> some View {
        let warnings = export.findings.filter { $0.severity == .warning }
        let notes = export.findings.filter { $0.severity == .note }
        if export.isFolder {
            Section("Files") {
                ForEach(export.files, id: \.path) { Text($0.path) }
            }
        }
        if !warnings.isEmpty {
            Section("Shown Differently") { rows(warnings) }
        }
        if !notes.isEmpty {
            Section("Notes") { rows(notes) }
        }
    }

    private func rows(_ findings: [StyleDiagnostic]) -> some View {
        ForEach(findings, id: \.self) { finding in
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.subject)
                Text(finding.detail).font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(finding.subject): \(finding.detail)")
        }
    }

    private func update() async {
        let style = style
        let settings = settings
        let page = hasPages ? pageStyles.first { $0.id == settings.pageStyle } : nil
        let result = await Task.detached {
            Result { try StyleExporter.export(style, as: settings.format, options: .init(mode: settings.mode, pageStyle: page)) }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let value):
            export = value
            problem = nil
        case .failure(let error):
            export = nil
            problem = error.localizedDescription
        }
    }

    private func prepare() {
        guard let export else { return }
        do {
            file = try StyleExportDocument(export)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// The exported file or folder on its way to the save panel.
struct StyleExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.data, .folder]
    static let writableContentTypes: [UTType] = [.data, .folder, .json] + StyleExportFormat.allCases.map { contentType(of: $0) }

    let name: String
    let contentType: UTType
    private let data: Data?
    private let files: [StyleExportFile]

    init(_ export: StyleExport) throws {
        name = export.fileName
        files = export.files
        contentType = export.isFolder ? .folder : Self.contentType(of: export.format)
        data = try export.fileData()
    }

    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    static func contentType(of format: StyleExportFormat) -> UTType {
        format == .designTokens ? .json : UTType(filenameExtension: format.fileExtension) ?? .data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        if let data { return FileWrapper(regularFileWithContents: data) }
        // An export is one flat folder; only archives have folders inside.
        return FileWrapper(directoryWithFileWrappers: Dictionary(
            uniqueKeysWithValues: files.map { ($0.path, FileWrapper(regularFileWithContents: $0.data)) }))
    }
}
#endif
