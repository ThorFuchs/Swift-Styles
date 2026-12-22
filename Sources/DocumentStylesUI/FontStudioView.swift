#if canImport(SwiftUI)
import DocumentStyleTokens
import DocumentStyles
import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if canImport(CoreText)
import CoreText
#endif

/// The two parts of Font Studio.
public enum FontStudioTab: String, CaseIterable, Identifiable, Sendable {
    /// The provider catalog with every family's state at its revision.
    case discover
    /// The faces pickers offer: this document's plus this session's.
    case use

    public var id: String { rawValue }
    public var title: String { self == .discover ? "Discover" : "Use" }
}

/// Font Studio: “Discover” lists the catalog, “Use” binds faces to the style's selectors.
///
/// Every window shows the same session faces (`FontSessionModel`), so a face added in one window
/// is offered in the others. Only faces whose bytes were checked are offered; a personal file needs
/// an explicit choice, a license and its origin. Faces are told apart by their bytes, never by name.
public struct FontStudioView: View {
    private let fonts: FontSessionModel
    private let style: StyleStudioModel?
    @State private var tab = FontStudioTab.discover
    @State private var query = ""
    @State private var state: String?
    @State private var family: String?
    @State private var importing = false
    @State private var pending: PendingImport?

    /// - Parameters:
    ///   - fonts: The session's faces, shared by every window.
    ///   - style: The Style Studio window whose selectors “Use” binds, or `nil` for Font Studio on its own.
    public init(fonts: FontSessionModel, style: StyleStudioModel? = nil) {
        self.fonts = fonts
        self.style = style
    }

    public var body: some View {
        VStack(spacing: 0) {
            Picker("Font Studio", selection: $tab) {
                ForEach(FontStudioTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            .accessibilityIdentifier("font-studio.tab")
            Divider()
            switch tab {
            case .discover: discover
            case .use: use
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { pending = PendingImport.read(url) }
        }
        .sheet(item: $pending) { item in
            FontImportSheet(item: item, fonts: fonts) { pending = nil }
        }
    }

    // MARK: Discover

    private var discover: some View {
        let families = fonts.studio?.discover(query: query, state: state) ?? []
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    TextField("Search families", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search font families")
                        .accessibilityIdentifier("font-studio.search")
                    Picker("State", selection: $state) {
                        Text("All").tag(String?.none)
                        ForEach(["runtime", "sourceOnly", "catalogOnly"], id: \.self) { name in
                            Text("\(Self.stateTitle(name)) (\(fonts.studio?.stateCounts[name] ?? 0))").tag(Optional(name))
                        }
                    }
                    .frame(maxWidth: 200)
                    .accessibilityLabel("Catalog state")
                    .accessibilityIdentifier("font-studio.state")
                }
                .padding(8)
                List(families, id: \.familyID, selection: $family) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text(Self.stateTitle(item.state))
                            .font(.caption)
                            .foregroundStyle(item.state == "runtime" ? Color.primary : Color.secondary)
                    }
                    .tag(item.familyID)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.name), \(Self.stateTitle(item.state))")
                }
                .accessibilityIdentifier("font-studio.families")
                if let studio = fonts.studio {
                    Text("\(studio.projection.catalogRevision) · \(studio.revision.prefix(7)) · \(families.count) families")
                        .font(.caption).foregroundStyle(.secondary).padding(6)
                }
            }
            .frame(minWidth: 260)
            Divider()
            familyDetail(families.first { $0.familyID == family })
                .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay {
            if fonts.studio == nil {
                ContentUnavailableView("No Catalog", systemImage: "textformat",
                                       description: Text("This app has no font catalog. Import a font file to use it."))
            }
        }
    }

    @ViewBuilder private func familyDetail(_ item: FontStudio.Family?) -> some View {
        if let item {
            let faces = fonts.verified.filter { $0.familyID == item.familyID }
            Form {
                Section(item.name) {
                    LabeledContent("State", value: Self.stateTitle(item.state))
                    LabeledContent("Selector", value: item.selector)
                    if let category = item.category { LabeledContent("Category", value: category) }
                }
                Section("Faces") {
                    if item.state != "runtime" {
                        Text(item.state == "sourceOnly"
                             ? "The provider keeps the sources of this family but ships no checked font files at this revision."
                             : "The catalog lists this family without files at this revision.")
                            .foregroundStyle(.secondary)
                    } else if faces.isEmpty {
                        let packs = Set(fonts.unavailable.compactMap { id, reason -> String? in
                            guard id.hasPrefix(item.familyID + "/"), case .packNotLinked(let pack) = reason else { return nil }
                            return pack
                        })
                        Text(packs.isEmpty
                             ? "No face of this family matched its recorded digest."
                             : "This family ships in the \(packs.sorted().joined(separator: ", ")) pack, which this app doesn't link.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(faces, id: \.faceID) { face in
                        Toggle(isOn: Binding(get: { fonts.contains(face) },
                                             set: { $0 ? fonts.add(face) : fonts.remove(face) })) {
                            VStack(alignment: .leading) {
                                Text("\(face.weight) \(face.style)")
                                Text("\(face.faceID) · \(face.sha256.prefix(12))").font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityLabel("Offer \(face.familyName) \(face.weight) \(face.style) in this session")
                    }
                }
                Section {
                    Button("Import Font File…", systemImage: "square.and.arrow.down") { importing = true }
                        .accessibilityIdentifier("font-studio.import")
                }
            }
            .formStyle(.grouped)
        } else {
            VStack(spacing: 12) {
                ContentUnavailableView("Select a Family", systemImage: "textformat",
                                       description: Text("Runtime families can be added to this session."))
                Button("Import Font File…", systemImage: "square.and.arrow.down") { importing = true }
            }
        }
    }

    // MARK: Use

    private var selection: FontSelection {
        if let style { FontSelection(project: style.sources, session: fonts.faces) } else { FontSelection(session: fonts.faces) }
    }

    private var use: some View {
        let selection = selection
        return Form {
            if !selection.conflicts.isEmpty {
                Section("Same Name, Different Files") {
                    ForEach(selection.conflicts, id: \.familyName) { conflict in
                        Label("\(conflict.familyName) \(conflict.weight) \(conflict.style): \(conflict.sha256.count) different files. Pick by file below.",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            if let style {
                Section {
                    ForEach(style.fontSelectors, id: \.self) { selector in
                        SelectorPicker(selector: selector, style: style, fonts: fonts, entries: selection.entries)
                    }
                } header: {
                    Text("Faces of \(style.session.project)")
                } footer: {
                    Text("Binding a face changes this window's draft. Apply writes it into the style.")
                }
            }
            Section("Offered Faces") {
                if selection.entries.isEmpty {
                    Text("No faces yet. Add faces in Discover or import a file.").foregroundStyle(.secondary)
                }
                ForEach(selection.entries, id: \.face.sha256) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entry.face.familyName) \(entry.face.weight) \(entry.face.style)")
                        Text("\(entry.inDocument ? "In document" : "This session") · \(entry.face.origin.rawValue) · \(entry.face.license) · \(entry.face.sha256.prefix(12))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .formStyle(.grouped)
    }

    static func stateTitle(_ state: String) -> String {
        switch state {
        case "runtime": "Ready"
        case "sourceOnly": "Sources only"
        case "catalogOnly": "Listed only"
        default: state
        }
    }
}

/// Binds one selector to a face, chosen by its bytes.
private struct SelectorPicker: View {
    let selector: String
    let style: StyleStudioModel
    let fonts: FontSessionModel
    let entries: [FontSelection.Entry]

    var body: some View {
        let current = style.sources.fontBindings[selector]
        Picker(selector, selection: Binding(
            get: { current.map { "\($0.sha256):\($0.faceIndex)" } ?? "" },
            set: { key in
                guard let current, let entry = entries.first(where: { "\($0.face.sha256):\($0.face.faceIndex)" == key }) else { return }
                let binding = entry.face.binding(
                    provider: entry.face.origin == .catalog ? (fonts.studio?.provider ?? current.provider) : "local",
                    revision: entry.face.origin == .catalog ? (fonts.studio?.revision ?? current.revision) : entry.face.sha256,
                    catalogRevision: entry.face.origin == .catalog ? fonts.studio?.projection.catalogRevision : nil,
                    generic: current.generic)
                style.edit { try $0.setFontBinding(selector, binding) }
            })) {
            ForEach(entries, id: \.face.sha256) { entry in
                Text("\(entry.face.familyName) \(entry.face.weight) \(entry.face.style) · \(entry.face.sha256.prefix(8))")
                    .tag("\(entry.face.sha256):\(entry.face.faceIndex)")
            }
        }
        .accessibilityIdentifier("font-studio.selector.\(selector)")
    }
}

/// A font file the person picked, with the names read from the file itself.
struct PendingImport: Identifiable {
    let id = UUID()
    let url: URL
    let data: Data?
    let familyName: String
    let postScriptName: String
    let weight: Int
    let italic: Bool
    let error: String?

    static func read(_ url: URL) -> PendingImport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            return PendingImport(url: url, data: nil, familyName: "", postScriptName: "", weight: 400, italic: false,
                                 error: "The file could not be read.")
        }
        #if canImport(CoreText)
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              let first = descriptors.first else {
            return PendingImport(url: url, data: data, familyName: "", postScriptName: "", weight: 400, italic: false,
                                 error: "The file holds no font.")
        }
        let font = CTFontCreateWithFontDescriptor(first, 12, nil)
        let family = CTFontCopyFamilyName(font) as String
        let postScript = CTFontCopyPostScriptName(font) as String
        let traits = CTFontCopyTraits(font) as NSDictionary
        let symbolic = (traits[kCTFontSymbolicTrait] as? NSNumber)?.uint32Value ?? 0
        let weightTrait = (traits[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
        let weights: [(Double, Int)] = [(-0.8, 100), (-0.6, 200), (-0.4, 300), (0, 400), (0.23, 500), (0.3, 600),
                                        (0.4, 700), (0.56, 800), (0.62, 900)]
        let weight = weights.min { abs($0.0 - weightTrait) < abs($1.0 - weightTrait) }?.1 ?? 400
        return PendingImport(url: url, data: data, familyName: family, postScriptName: postScript, weight: weight,
                             italic: symbolic & CTFontSymbolicTraits.traitItalic.rawValue != 0,
                             error: descriptors.count > 1 ? "This collection holds \(descriptors.count) faces; the first is offered." : nil)
        #else
        return PendingImport(url: url, data: data, familyName: url.deletingPathExtension().lastPathComponent,
                             postScriptName: "", weight: 400, italic: false, error: nil)
        #endif
    }
}

/// Admits a personal file: explicit choice, license and origin, bytes checked.
private struct FontImportSheet: View {
    let item: PendingImport
    let fonts: FontSessionModel
    let done: () -> Void
    @State private var license = ""
    @State private var provenance = ""
    @State private var chosen = false
    @State private var refusal: String?

    var body: some View {
        Form {
            Section("File") {
                LabeledContent("Name", value: item.url.lastPathComponent)
                LabeledContent("Family", value: item.familyName)
                LabeledContent("Weight", value: "\(item.weight)")
                LabeledContent("Style", value: item.italic ? "italic" : "normal")
                if let error = item.error { Text(error).foregroundStyle(.orange) }
            }
            Section("Rights and Origin") {
                TextField("License", text: $license, prompt: Text("For example OFL-1.1"))
                    .accessibilityIdentifier("font-import.license")
                TextField("Origin", text: $provenance, prompt: Text("Where the file came from"))
                    .accessibilityIdentifier("font-import.origin")
                Toggle("I choose to use this file in my documents", isOn: $chosen)
                    .accessibilityIdentifier("font-import.chosen")
            }
            if let refusal {
                Text(refusal).foregroundStyle(.red).accessibilityIdentifier("font-import.refusal")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 360)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add to Session", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(item.data == nil || item.familyName.isEmpty)
            }
        }
    }

    private func add() {
        guard let data = item.data else { return }
        let digest = ResourceDigest.sha256(data)
        let face = FontStudioFace(
            origin: .personal, familyID: item.familyName.lowercased().replacingOccurrences(of: " ", with: "-"),
            familyName: item.familyName, faceID: item.postScriptName.isEmpty ? item.familyName : item.postScriptName,
            file: item.url.lastPathComponent, sha256: digest, faceIndex: 0, weight: item.weight,
            style: item.italic ? "italic" : "normal", license: license, provenance: provenance)
        do {
            fonts.add(try FontStudio.admit(face, bytes: data, chosen: chosen))
            done()
        } catch {
            switch error {
            case .notChosen: refusal = "Confirm that you choose to use this file."
            case .missingLicense: refusal = "Enter the file's license."
            case .missingProvenance: refusal = "Enter where the file came from."
            case .digestMismatch: refusal = "The file changed while it was read."
            case .invalidFace(let detail): refusal = "The file's names are incomplete: \(detail)."
            }
        }
    }
}
#endif
