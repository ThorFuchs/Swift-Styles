#if os(macOS)
import CoreText
import FontLibrary
import ResourceDelivery
import SwiftUI

/// The Google Fonts catalog in the font library's window.
struct GoogleFontsPane: View {
    let model: FontLibraryModel
    let search: String
    let layout: FontLibraryLayout
    let newestFirst: Bool
    @Binding var selection: String?
    let openDetails: (String) -> Void

    @State private var category: String?
    @State private var key = ""

    static func id(_ family: GoogleFontFamily) -> String { "google:\(family.family)" }

    private var families: [GoogleFontFamily] {
        let found = GoogleFontsBrowser.search(model.catalog, query: search, category: category)
        guard newestFirst else { return found }
        return found.sorted { ($0.lastModified ?? "", $1.family) > ($1.lastModified ?? "", $0.family) }
    }

    var body: some View {
        let families = self.families
        VStack(alignment: .leading, spacing: 10) {
            if !model.hasGoogleFontsKey { connection.padding(.horizontal, 22) }
            HStack(spacing: 10) {
                Picker("Category", selection: $category) {
                    Text("All Categories").tag(String?.none)
                    ForEach(GoogleFontsBrowser.categories, id: \.self) { Text($0.capitalized).tag(Optional($0)) }
                }
                .labelsHidden()
                .fixedSize()
                if let date = model.catalogDate {
                    Text("\(families.count) \(families.count == 1 ? "family" : "families") · catalog from \(date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.loadingCatalog { ProgressView().controlSize(.small) }
                if model.hasGoogleFontsKey {
                    Menu("Catalog", systemImage: "ellipsis.circle") {
                        Button("Refresh Catalog") { Task { await model.loadCatalog(refresh: true) } }
                        Button("Remove API Key", role: .destructive) { model.deleteGoogleFontsKey() }
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 24)
            if let failure = model.googleFontsFailure {
                Text(failure).font(.caption).foregroundStyle(.red).padding(.horizontal, 24)
            }
            if families.isEmpty {
                ContentUnavailableView(
                    model.catalog.isEmpty ? "No Catalog Yet" : "No Matching Fonts", systemImage: "textformat",
                    description: Text(
                        model.catalog.isEmpty
                            ? "The catalog appears here once an API key is saved."
                            : "Try another name or category.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FontTiles(items: families, layout: layout) { tile($0) }
            }
        }
        .task { await model.loadCatalog() }
    }

    private func tile(_ family: GoogleFontFamily) -> some View {
        let installed = model.installedVariants(of: family)
        return FontTile(
            layout: layout, isSelected: selection == Self.id(family), name: family.family,
            detail: "\(family.category.capitalized) · \(family.variants.count) style\(family.variants.count == 1 ? "" : "s")",
            sampleWidth: 164, select: { selection = Self.id(family) },
            open: installed.isEmpty ? nil : { openDetails(family.family) }
        ) {
            GoogleFontNamePreview(family: family, model: model)
        } accessory: {
            if model.downloading.contains(family.family) {
                ProgressView().controlSize(.small)
            } else if installed.isEmpty {
                Button("Download", systemImage: "arrow.down.circle") {
                    selection = Self.id(family)
                    Task { await model.download(family, variants: [family.preferredVariant]) }
                }
                .controlSize(.small)
                .disabled(GoogleFontsPolicy.fontURL(family.files[family.preferredVariant] ?? "") == nil)
                .accessibilityLabel("Download \(family.family)")
            } else {
                Label("In the library", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("Connect Google Fonts", systemImage: "key").font(.subheadline.weight(.semibold))
                Spacer()
                if let url = URL(string: "https://developers.google.com/fonts/docs/developer_api") {
                    Link("Get a Key", destination: url).font(.caption)
                }
            }
            Text("The catalog needs a free API key. It stays in your Keychain.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                SecureField("Google Fonts Developer API key", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Google Fonts Developer API key")
                Button("Save Key") {
                    model.saveGoogleFontsKey(key)
                    key = ""
                    Task { await model.loadCatalog(refresh: true) }
                }
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(13)
        .background(Color.tileBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The name of a Google Fonts family in itself: in the installed font, or in
/// Google's menu font. Until that is there, the name is gray.
struct GoogleFontNamePreview: View {
    let family: GoogleFontFamily
    let model: FontLibraryModel

    @State private var menuFont: CTFont?

    /// An installed face of the family.
    private var installed: String? {
        guard !model.installedVariants(of: family).isEmpty else { return nil }
        return model.faces(of: family.family).map(\.postScriptName).first(where: FontPreviewRegistry.isUsable)
    }

    var body: some View {
        Group {
            if let installed {
                Text(family.family).font(.custom(installed, size: 28))
            } else if let menuFont {
                Text(family.family).font(Font(menuFont))
            } else {
                Text(family.family).font(.title3).foregroundStyle(.tertiary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.35)
        .padding(.horizontal, 8)
        .task(id: family.menu) {
            guard installed == nil, let store = model.store else { return }
            menuFont = await MenuFontCache.font(for: family, in: store)
        }
    }
}

/// Google's menu fonts, made from their bytes. They are never registered, so
/// no other text can use them by name.
@MainActor
enum MenuFontCache {
    private static let cache: NSCache<NSString, CTFont> = {
        let cache = NSCache<NSString, CTFont>()
        cache.countLimit = 400
        return cache
    }()

    static func font(for family: GoogleFontFamily, in store: FontAssetStore) async -> CTFont? {
        guard let name = GoogleFontsMenuFonts.fileName(for: family) else { return nil }
        if let font = cache.object(forKey: name as NSString) { return font }
        guard let data = await GoogleFontsMenuFonts(store: store).font(for: family), !Task.isCancelled,
            let provider = CGDataProvider(data: data as CFData), let graphics = CGFont(provider)
        else { return nil }
        let font = CTFontCreateWithGraphicsFont(graphics, 28, nil, nil)
        cache.setObject(font, forKey: name as NSString)
        return font
    }
}

/// The families an app offers to load, with size and license before
/// anything is transferred.
struct LoadableFontsPane: View {
    let model: LoadableFontsModel
    let search: String
    @Binding var selection: String?

    static func id(_ pack: ResourcePack) -> String { "pack:\(pack.id)" }

    /// The PostScript name to show a loaded family in. Before it is loaded,
    /// no other font stands in for it.
    static func sample(of pack: ResourcePack, in model: LoadableFontsModel) -> String? {
        let usable = model.faces(of: pack).filter { FontPreviewRegistry.isUsable($0.postScriptName) }
        return (usable.first { $0.styleName == "Regular" } ?? usable.first)?.postScriptName
    }

    private var packs: [ResourcePack] {
        search.isEmpty
            ? model.packs
            : model.packs.filter {
                $0.title.localizedStandardContains(search) || $0.group?.localizedStandardContains(search) == true
            }
    }

    var body: some View {
        if packs.isEmpty {
            ContentUnavailableView.search(text: search).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            FontTiles(items: packs, layout: .list) { pack in
                FontTile(
                    layout: .list, isSelected: selection == Self.id(pack), name: pack.title, detail: pack.summary,
                    sampleWidth: 164, select: { selection = Self.id(pack) }
                ) {
                    if let name = Self.sample(of: pack, in: model) {
                        Text(pack.title).font(.custom(name, size: 22)).lineLimit(2).minimumScaleFactor(0.5).padding(8)
                    } else {
                        Text("Preview after loading").font(.caption2).foregroundStyle(.secondary)
                    }
                } accessory: {
                    LoadableFontAction(model: model, pack: pack)
                }
            }
        }
    }
}

/// Load, progress with Cancel, or the mark of a loaded family.
struct LoadableFontAction: View {
    let model: LoadableFontsModel
    let pack: ResourcePack

    var body: some View {
        switch model.state(of: pack) {
        case .loaded:
            Label("In the library", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
        case .loading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: Double(progress.completedBytes), total: Double(max(progress.totalBytes, 1)))
                    .frame(width: 70)
                    .accessibilityLabel("Loading \(pack.title)")
                Button("Cancel") { model.cancel(pack) }.controlSize(.small)
            }
        case .notLoaded: button("Load")
        case .failed(let message): button("Try Again").help(message)
        }
    }

    private func button(_ title: String) -> some View {
        Button(title, systemImage: "arrow.down.circle") { Task { await model.load(pack) } }
            .controlSize(.small)
            .accessibilityLabel("\(title) \(pack.title), \(pack.formattedSize)")
            .accessibilityIdentifier("font-library.load.\(pack.id)")
    }
}
#endif
