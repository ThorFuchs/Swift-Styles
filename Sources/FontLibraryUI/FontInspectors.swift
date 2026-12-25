#if canImport(SwiftUI)
import FontLibrary
import ResourceDelivery
import SwiftUI

/// The family's license in google/fonts, for a font installed from there.
struct OfficialLicenseLink: View {
    let receipt: GoogleFontInstallReceipt?

    var body: some View {
        if let receipt, let url = URL(string: receipt.licenseURL), url.scheme == "https",
            url.host == "raw.githubusercontent.com"
        {
            Link("Official License", destination: url)
        }
    }
}
#endif

#if os(macOS)
private enum FontInspectorTab: String, CaseIterable {
    case overview = "Overview"
    case styles = "Styles"
    case source = "Source"
    case license = "License"
}

/// The frame of every inspector.
private struct InspectorPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) { content }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollContentBackground(.hidden)
    }
}

private struct InspectorTabs: View {
    @Binding var tab: FontInspectorTab

    var body: some View {
        Picker("Font Information", selection: $tab) {
            ForEach(FontInspectorTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

private struct Caption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// A family of the library or the system.
struct FontFamilyInspector: View {
    let item: FontLibraryItem
    let model: FontLibraryModel
    let source: String
    /// The license text of a family the app loaded.
    let loadedLicense: String?
    let note: String?
    /// `nil` while the details are open.
    let openDetails: (() -> Void)?
    let remove: () -> Void

    @State private var tab = FontInspectorTab.overview

    var body: some View {
        InspectorPage {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name).font(.title2.weight(.semibold))
                Spacer(minLength: 6)
                if item.isManaged {
                    let isFavorite = model.isFavorite(item.faces)
                    Button(
                        isFavorite ? "Remove from Favorites" : "Add to Favorites",
                        systemImage: isFavorite ? "star.fill" : "star"
                    ) { model.setFavorite(!isFavorite, for: item.faces) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
                    .accessibilityIdentifier("font-library.favorite")
                }
            }
            if let openDetails {
                Button("Show Details", systemImage: "character.book.closed", action: openDetails)
                    .controlSize(.small)
                    .accessibilityIdentifier("font-library.details")
            }
            InspectorTabs(tab: $tab)
            switch tab {
            case .overview: overview
            case .styles: styles
            case .source: provenance
            case .license: license
            }
        }
    }

    private var specimenName: String? {
        guard item.isManaged else { return item.name }
        return item.sample.map(\.postScriptName).flatMap { FontPreviewRegistry.isUsable($0) ? $0 : nil }
    }

    @ViewBuilder private var overview: some View {
        FontSpecimenEditor(name: specimenName) {
            Label("Preview unavailable", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        }
        Divider()
        LabeledContent("Source", value: source)
        if item.isManaged {
            LabeledContent("Styles", value: "\(item.faces.count)")
            LabeledContent("Size", value: size)
            LabeledContent("License", value: item.faces.first?.licenseStatus ?? FontFace.notVerified)
            if item.newest > .distantPast {
                LabeledContent("Added", value: item.newest.formatted(date: .abbreviated, time: .omitted))
            }
        }
        if let note { Caption(note) }
        if item.isManaged {
            Button("Remove from Library…", systemImage: "trash", role: .destructive, action: remove)
        }
    }

    /// The size of the font files, each counted once.
    private var size: String {
        let files = Dictionary(item.faces.map { ($0.assetFileName, $0.byteCount) }) { first, _ in first }
        return ByteCountFormatter.string(fromByteCount: Int64(files.values.reduce(0, +)), countStyle: .file)
    }

    @ViewBuilder private var styles: some View {
        if item.isManaged {
            ForEach(item.faces) { face in
                VStack(alignment: .leading, spacing: 3) {
                    Text(face.styleName)
                    Text(face.postScriptName).font(.caption2).foregroundStyle(.secondary)
                }
                Divider()
            }
        } else {
            ForEach(SystemFonts.faces(of: item.name)) { face in
                Text(face.style)
                Divider()
            }
        }
    }

    @ViewBuilder private var provenance: some View {
        if item.isManaged {
            ForEach(item.faces) { face in
                Text(face.originalFileName).font(.callout)
                Text("SHA-256: \(face.assetSHA256)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Divider()
            }
        } else {
            Caption("macOS provides this family. No font file was copied into the library.")
        }
    }

    @ViewBuilder private var license: some View {
        if let face = item.faces.first {
            if let text = model.licenseText(for: face) ?? loadedLicense {
                Label(face.licenseStatus, systemImage: "checkmark.shield").foregroundStyle(.secondary)
                OfficialLicenseLink(receipt: model.receipt(for: face))
                Text(text).font(.caption).textSelection(.enabled)
            } else {
                Label("License not verified", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                Caption("Importing a font doesn’t give you the right to pass it on or to embed it in documents.")
            }
        } else {
            Caption("Whether you may embed this font depends on its license from macOS.")
        }
    }
}

/// A family of the Google Fonts catalog.
struct GoogleFontInspector: View {
    let family: GoogleFontFamily
    let model: FontLibraryModel
    let openDetails: () -> Void

    @State private var tab = FontInspectorTab.overview
    @State private var variant: String

    init(family: GoogleFontFamily, model: FontLibraryModel, openDetails: @escaping () -> Void) {
        self.family = family
        self.model = model
        self.openDetails = openDetails
        _variant = State(initialValue: family.preferredVariant)
    }

    private var installed: Set<String> { model.installedVariants(of: family) }

    /// The library's face of the chosen style.
    private var installedFace: (face: FontFace, receipt: GoogleFontInstallReceipt)? {
        model.faces.lazy.compactMap { face in model.receipt(for: face).map { (face, $0) } }
            .first { $0.1.family == family.family && $0.1.variant == variant }
    }

    var body: some View {
        let own = installed.contains(variant) ? installedFace : nil
        InspectorPage {
            Text(family.family).font(.title2.weight(.semibold))
            Caption("Google Fonts · \(family.category.capitalized)")
            if !installed.isEmpty {
                Button("Show Details", systemImage: "character.book.closed", action: openDetails).controlSize(.small)
            }
            InspectorTabs(tab: $tab)
            switch tab {
            case .overview:
                FontSpecimenEditor(name: own?.face.postScriptName) {
                    GoogleFontNamePreview(family: family, model: model)
                }
                LabeledContent("Styles", value: "\(family.variants.count)")
                LabeledContent("Subsets", value: family.subsets.joined(separator: ", "))
                if let version = family.version { LabeledContent("Version", value: version) }
            case .styles:
                ForEach(GoogleFontsBrowser.sortedVariants(family.variants), id: \.self) { style in
                    HStack {
                        Text(GoogleFontsBrowser.title(of: style))
                        Spacer()
                        if installed.contains(style) {
                            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                                .accessibilityLabel("In the library")
                        }
                    }
                    Divider()
                }
            case .source:
                if let own {
                    LabeledContent("Catalog version", value: own.receipt.catalogVersion)
                    Text("SHA-256: \(own.receipt.fontSHA256)")
                        .font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                } else {
                    Caption("This style isn’t in the library.")
                }
            case .license:
                if let own, let text = model.licenseText(for: own.face) {
                    Label(own.receipt.license, systemImage: "checkmark.shield").foregroundStyle(.secondary)
                    OfficialLicenseLink(receipt: own.receipt)
                    Text(text).font(.caption).textSelection(.enabled)
                } else {
                    Caption(
                        "The license is looked up in Google’s font repository and checked before a download. "
                            + "A family without one isn’t installed.")
                }
            }
            Divider()
            Picker("Style", selection: $variant) {
                ForEach(GoogleFontsBrowser.sortedVariants(family.variants), id: \.self) {
                    Text(GoogleFontsBrowser.title(of: $0)).tag($0)
                }
            }
            .disabled(family.variants.isEmpty)
            if installed.contains(variant) {
                Label("In the library", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            } else {
                HStack {
                    Button("Download", systemImage: "arrow.down.circle") {
                        Task { await model.download(family, variants: [variant]) }
                    }
                    .buttonStyle(.borderedProminent)
                    let missing = family.variants.filter { !installed.contains($0) }
                    if missing.count > 1 {
                        Button("All Styles") {
                            Task { await model.download(family, variants: GoogleFontsBrowser.sortedVariants(missing)) }
                        }
                    }
                    if model.downloading.contains(family.family) { ProgressView().controlSize(.small) }
                }
                .disabled(model.downloading.contains(family.family))
            }
            if let failure = model.googleFontsFailure { Caption(failure) }
        }
    }
}

/// A family the app offers to load.
struct LoadableFontInspector: View {
    let model: LoadableFontsModel
    let pack: ResourcePack

    @State private var confirmsRemoval = false
    @State private var problem: String?

    var body: some View {
        let state = model.state(of: pack)
        InspectorPage {
            Text(pack.title).font(.title2.weight(.semibold))
            FontSpecimenEditor(name: LoadableFontsPane.sample(of: pack, in: model)) {
                Caption("Preview after loading")
            }
            if state == .loaded {
                Label("In the library", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                Button("Remove…", systemImage: "trash", role: .destructive) { confirmsRemoval = true }
            } else {
                LoadableFontAction(model: model, pack: pack)
            }
            if case .failed(let message) = state { Caption(message) }
            if let problem { Caption(problem) }
            Divider()
            if let group = pack.group { LabeledContent("Category", value: group.capitalized) }
            LabeledContent("Font files", value: "\(LoadableFontsModel.fontFiles(of: pack).count)")
            LabeledContent("Size", value: pack.formattedSize)
            LabeledContent("Version", value: pack.version)
            LabeledContent("License", value: LoadableFontsModel.license)
            if let text = model.licenseText(of: pack) {
                DisclosureGroup("License Text") { Text(text).font(.caption).textSelection(.enabled) }
            }
            Caption(
                "Loading contacts this app’s font server, which sees your network address. "
                    + "Nothing about your documents is sent.")
        }
        .confirmationDialog("Remove \(pack.title)?", isPresented: $confirmsRemoval) {
            Button("Remove", role: .destructive) {
                Task {
                    do {
                        problem = nil
                        try await model.remove(pack)
                    } catch { problem = error.localizedDescription }
                }
            }
        } message: {
            Text("Documents that use this font can’t show it until you load it again.")
        }
    }
}
#endif
