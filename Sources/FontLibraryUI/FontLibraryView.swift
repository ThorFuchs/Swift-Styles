#if canImport(SwiftUI)
import FontLibrary
import SwiftUI
import UniformTypeIdentifiers

/// The font library: its families, each opening its detail, with import,
/// Google Fonts and removal. Shows each face in itself.
public struct FontLibraryView: View {
    private let model: FontLibraryModel
    private let hint: String
    @State private var importing = false
    @State private var browsingGoogleFonts = false
    @State private var path: [String] = []

    /// - Parameters:
    ///   - model: The app's library.
    ///   - hint: What the fonts are for, shown while the library is empty.
    public init(
        model: FontLibraryModel,
        hint: String = "Import .ttf or .otf files, or download from Google Fonts, to use them in documents."
    ) {
        self.model = model
        self.hint = hint
    }

    public var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.faces.isEmpty {
                    ContentUnavailableView("No Fonts", systemImage: "textformat", description: Text(hint))
                }
                ForEach(model.families, id: \.self) { family in
                    NavigationLink(value: family) {
                        FontFamilyRow(family: family, faces: model.faces(of: family))
                    }
                    .contextMenu {
                        Button("Remove Family", role: .destructive) { model.remove(model.faces(of: family)) }
                    }
                }
                .onDelete { offsets in
                    let families = model.families
                    model.remove(offsets.flatMap { model.faces(of: families[$0]) })
                }
            }
            .navigationDestination(for: String.self) { family in
                FontFamilyDetailView(family: family, model: model)
            }
            .safeAreaInset(edge: .bottom) {
                if let failure = model.failure {
                    Text(failure).font(.callout).foregroundStyle(.red).padding(8)
                }
            }
            .navigationTitle("Fonts")
            .toolbar {
                ToolbarItem {
                    Button("Import Fonts…", systemImage: "plus") { importing = true }
                }
                ToolbarItem {
                    Button("Google Fonts…", systemImage: "globe") { browsingGoogleFonts = true }
                }
            }
        }
        .sheet(isPresented: $browsingGoogleFonts) { GoogleFontsView(model: model) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font], allowsMultipleSelection: true) {
            result in
            if case .success(let urls) = result { model.importFiles(urls) }
        }
    }
}

/// A family with its styles, in its regular face.
private struct FontFamilyRow: View {
    let family: String
    let faces: [FontFace]

    var body: some View {
        let sample = faces.first { $0.styleName == "Regular" } ?? faces.first
        VStack(alignment: .leading, spacing: 2) {
            Text(family)
                .font(sample.map { Font.custom($0.postScriptName, size: 19) } ?? Font.title3)
            Text(faces.map(\.styleName).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}
#endif
