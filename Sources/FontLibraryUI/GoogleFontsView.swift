#if canImport(SwiftUI)
import FontLibrary
import SwiftUI

/// Google Fonts for the font library: search the catalog and download
/// families with their licenses.
///
/// The catalog needs a Google Fonts Developer API key, kept in the
/// Keychain. A family is downloaded only after its license was found in
/// google/fonts and checked; the license is stored next to the font.
public struct GoogleFontsView: View {
    private let model: FontLibraryModel
    @State private var query: String
    @State private var category: String?
    @State private var key = ""
    @Environment(\.dismiss) private var dismiss

    /// - Parameters:
    ///   - model: The app's library.
    ///   - query: What to search for at first, such as a missing family.
    public init(model: FontLibraryModel, query: String = "") {
        self.model = model
        _query = State(initialValue: query)
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle("Google Fonts")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                    if model.hasGoogleFontsKey {
                        ToolbarItem {
                            Menu("Catalog", systemImage: "ellipsis.circle") {
                                Button("Refresh Catalog") { Task { await model.loadCatalog(refresh: true) } }
                                Button("Remove API Key", role: .destructive) { model.deleteGoogleFontsKey() }
                            }
                        }
                    }
                }
        }
        .frame(minWidth: 480, minHeight: 520)
        .task { await model.loadCatalog() }
    }

    @ViewBuilder private var content: some View {
        if !model.hasGoogleFontsKey && model.catalog.isEmpty {
            keyForm
        } else {
            VStack(spacing: 0) {
                Picker("Category", selection: $category) {
                    Text("All").tag(String?.none)
                    ForEach(GoogleFontsBrowser.categories, id: \.self) { Text($0.capitalized).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(8)
                List(GoogleFontsBrowser.search(model.catalog, query: query, category: category)) { family in
                    GoogleFontFamilyRow(family: family, model: model)
                }
                .overlay {
                    if model.loadingCatalog && model.catalog.isEmpty {
                        ProgressView("Loading the catalog…")
                    }
                }
                footer
            }
            .searchable(text: $query, prompt: "Search families")
        }
    }

    private var keyForm: some View {
        Form {
            Section {
                SecureField("API key", text: $key)
                Button("Save Key") {
                    model.saveGoogleFontsKey(key)
                    key = ""
                    Task { await model.loadCatalog(refresh: true) }
                }
                .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Google Fonts Developer API key")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The catalog of Google Fonts needs a free API key. It stays in your Keychain.")
                    if let url = URL(string: "https://developers.google.com/fonts/docs/developer_api") {
                        Link("Get a key", destination: url)
                    }
                    if let failure = model.googleFontsFailure {
                        Text(failure).foregroundStyle(.red)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var footer: some View {
        HStack {
            if let failure = model.googleFontsFailure {
                Text(failure).foregroundStyle(.red).lineLimit(3)
            } else if let date = model.catalogDate {
                Text(
                    "\(model.catalog.count) families · catalog from \(date.formatted(date: .abbreviated, time: .omitted))"
                )
                .foregroundStyle(.secondary)
            }
            Spacer()
            if model.loadingCatalog && !model.catalog.isEmpty { ProgressView().controlSize(.small) }
        }
        .font(.callout)
        .padding(8)
    }
}

/// A family of the catalog with its download buttons.
private struct GoogleFontFamilyRow: View {
    let family: GoogleFontFamily
    let model: FontLibraryModel

    var body: some View {
        let installed = model.installedVariants(of: family)
        let missing = GoogleFontsBrowser.sortedVariants(family.variants.filter { !installed.contains($0) })
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(family.family).font(.headline)
                Text(
                    "\(family.category) · \(family.variants.count) style\(family.variants.count == 1 ? "" : "s")"
                        + (installed.isEmpty ? "" : " · \(installed.count) in the library")
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.downloading.contains(family.family) {
                ProgressView().controlSize(.small)
            } else if missing.isEmpty {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel("In the library")
            } else {
                Menu("Download") {
                    Button("All Styles") { Task { await model.download(family, variants: missing) } }
                    Divider()
                    ForEach(missing, id: \.self) { variant in
                        Button(GoogleFontsBrowser.title(of: variant)) {
                            Task { await model.download(family, variants: [variant]) }
                        }
                    }
                } primaryAction: {
                    let first = missing.contains(family.preferredVariant) ? family.preferredVariant : missing[0]
                    Task { await model.download(family, variants: [first]) }
                }
                .fixedSize()
            }
        }
    }
}
#endif
