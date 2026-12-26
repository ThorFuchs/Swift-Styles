// Adapted from an app's font window with generic wording.
#if os(macOS)
import AppKit
import FontLibrary
import ResourceDelivery
import SwiftUI

/// The parts of the font library's window.
public enum FontLibrarySection: Hashable, Sendable {
    /// The library's and the system's fonts together.
    case all
    /// The fonts in the app's library.
    case library
    case system
    case google
    /// Families the app offers to load.
    case loadable
    case recent
    case favorites
    case collection(UUID)

    var title: String {
        switch self {
        case .all: "All Fonts"
        case .library: "My Fonts"
        case .system: "System Fonts"
        case .google: "Google Fonts"
        case .loadable: "More Fonts"
        case .recent: "Recently Added"
        case .favorites: "Favorites"
        case .collection: "Collection"
        }
    }

    var subtitle: String {
        switch self {
        case .all: "Your fonts and the fonts of this Mac."
        case .library: "Fonts in this app’s library."
        case .system: "Fonts that macOS offers. Exported documents may not contain them."
        case .google: "Find and download fonts from Google Fonts."
        case .loadable: "Open fonts that are loaded when you ask for them."
        case .recent: "Your fonts, the newest first."
        case .favorites: "Families you marked as favorites."
        case .collection: "A group of your own. A font can be in several."
        }
    }

    /// Whether it lists families of the library or the system.
    var listsFamilies: Bool { self != .google && self != .loadable }
}

enum FontLibraryLayout: String { case list, grid }

enum FontLibrarySort: String, CaseIterable {
    case family = "Family Name"
    case newest = "Recently Added"
}

/// A family in the browser. System families have no faces of the library.
struct FontLibraryItem: Identifiable {
    enum Source { case library, system }

    let name: String
    let source: Source
    let faces: [FontFace]
    let newest: Date

    var id: String { Self.id(name, source) }
    var isManaged: Bool { source == .library }
    /// The face that stands for the family.
    var sample: FontFace? { faces.first { $0.styleName == "Regular" } ?? faces.first }

    static func id(_ name: String, _ source: Source) -> String {
        source == .library ? "library:\(name)" : "system:\(name)"
    }
}

/// The font library as a window: the library, the system's fonts, Google
/// Fonts and families the app offers to load, with favorites, collections
/// and an inspector.
///
/// Windows that share a ``FontLibraryModel`` show the same library. What is
/// selected belongs to the window.
public struct FontLibraryStudio: View {
    let model: FontLibraryModel
    let loadable: LoadableFontsModel?
    let note: String?

    @State private var section: FontLibrarySection?
    @State private var selection: String?
    /// The family whose details fill the middle.
    @State private var details: String?
    @State private var search = ""
    @State private var layout = FontLibraryLayout.list
    @State private var sort = FontLibrarySort.family
    @State private var showsInspector = true
    @State private var visibleColumns = NavigationSplitViewVisibility.all
    @State private var room = Room.details
    /// Whether to show the inspector again when the window has room for it.
    @State private var inspectorReturns = true
    @State private var importing = false
    @State private var systemFamilies: [String] = []
    @State private var naming: CollectionNaming?
    @State private var collectionName = ""
    @State private var removing: FontLibraryItem?
    @State private var notice: String?

    /// What fits between the sidebar and the inspector.
    private enum Room {
        case neither, list, details

        init(width: CGFloat) {
            self = width < 1000 ? .neither : width < 1160 ? .list : .details
        }
    }

    /// Whether the inspector has to take the place of the sidebar.
    private var isNarrow: Bool { room == .neither || (room == .list && details != nil) }

    private enum CollectionNaming: Equatable {
        case new
        case rename(UUID)
    }

    /// - Parameters:
    ///   - model: The app's library.
    ///   - loadable: Families the app offers to load, if any.
    ///   - section: What the window shows first.
    ///   - family: The family of the library that is selected first.
    ///   - note: What the app uses the fonts for or can't do with them,
    ///     shown in the inspector.
    public init(
        model: FontLibraryModel, loadable: LoadableFontsModel? = nil, section: FontLibrarySection = .library,
        family: String? = nil, note: String? = nil
    ) {
        self.model = model
        self.loadable = loadable
        self.note = note
        _section = State(initialValue: section)
        _selection = State(initialValue: family.map { FontLibraryItem.id($0, .library) })
    }

    private var current: FontLibrarySection { section ?? .library }

    // MARK: Families

    private var libraryItems: [FontLibraryItem] {
        Dictionary(grouping: model.faces, by: \.familyName).map { name, faces in
            FontLibraryItem(
                name: name, source: .library, faces: FontLibraryIndex.sorted(faces),
                newest: faces.compactMap { model.organization.addedAt[$0.id] }.max() ?? .distantPast)
        }
    }

    private var systemItems: [FontLibraryItem] {
        // Fonts of the library are registered for this process, so macOS
        // lists them too.
        let own = Set(model.faces.map(\.familyName))
        return systemFamilies.filter { !own.contains($0) }
            .map { FontLibraryItem(name: $0, source: .system, faces: [], newest: .distantPast) }
    }

    private var allItems: [FontLibraryItem] {
        switch current {
        case .all: return libraryItems + systemItems
        case .library, .recent: return libraryItems
        case .system: return systemItems
        case .google, .loadable: return []
        case .favorites: return libraryItems.filter { model.isFavorite($0.faces) }
        case .collection(let id):
            let ids = Set(model.organization.collections.first { $0.id == id }?.faceIDs ?? [])
            return libraryItems.filter { $0.faces.contains { ids.contains($0.id) } }
        }
    }

    private var items: [FontLibraryItem] {
        let found =
            search.isEmpty
            ? allItems
            : allItems.filter { item in
                item.name.localizedStandardContains(search)
                    || item.faces.contains { $0.styleName.localizedStandardContains(search) }
            }
        let byDate = current == .recent || sort == .newest
        return found.sorted { lhs, rhs in
            if byDate, lhs.newest != rhs.newest { return lhs.newest > rhs.newest }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private var selectedItem: FontLibraryItem? {
        guard let selection else { return nil }
        return allItems.first { $0.id == selection }
    }

    private var title: String {
        if case .collection(let id) = current {
            return model.organization.collections.first { $0.id == id }?.name ?? current.title
        }
        return current.title
    }

    // MARK: Window

    public var body: some View {
        if model.store == nil {
            ContentUnavailableView(
                "Font Library Unavailable", systemImage: "externaldrive.badge.exclamationmark",
                description: Text(model.failure ?? "The font library’s folder is unavailable.")
            )
            .frame(minWidth: 640, minHeight: 450)
        } else {
            window
        }
    }

    private var window: some View {
        // The inspector is part of the middle column. As an `inspector` it
        // makes the content wider than a small window and pushes the sidebar out.
        NavigationSplitView(columnVisibility: $visibleColumns) {
            sidebar
        } detail: {
            HStack(spacing: 0) {
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsInspector {
                    Divider()
                    inspector.frame(width: 310).frame(maxHeight: .infinity)
                }
            }
            .toolbar { toolbar }
        }
        .searchable(text: $search, prompt: "Search font families")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font], allowsMultipleSelection: true) {
            result in
            switch result {
            case .success(let urls): importFiles(urls)
            case .failure(let error): notice = error.localizedDescription
            }
        }
        .alert(
            naming == .new ? "New Collection" : "Rename Collection",
            isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
        ) {
            TextField("Name", text: $collectionName)
            Button("Cancel", role: .cancel) {}
            Button(naming == .new ? "Create" : "Rename") { [naming] in saveCollection(naming) }
        }
        .alert(
            "Font Library", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .confirmationDialog(
            "Remove \(removing?.name ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { item in
            Button("Remove", role: .destructive) { remove(item) }
        } message: { _ in
            Text("Documents that use this font can’t show it until you add it again.")
        }
        .task { systemFamilies = NSFontManager.shared.availableFontFamilies }
        .onReceive(NotificationCenter.default.publisher(for: NSFont.fontSetChangedNotification)) { _ in
            systemFamilies = NSFontManager.shared.availableFontFamilies
        }
        .onChange(of: section) {
            selection = nil
            details = nil
        }
        .onChange(of: model.failure) { _, failure in
            guard let failure else { return }
            notice = failure
            model.clearFailure()
        }
        .frame(minWidth: 880, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .onGeometryChange(for: Room.self) { Room(width: $0.size.width) } action: { room = $0 }
        .onChange(of: isNarrow) { _, isNarrow in
            if isNarrow { inspectorReturns = showsInspector }
            showsInspector = !isNarrow && inspectorReturns
            visibleColumns = .all
        }
        .onChange(of: showsInspector) { _, isShown in
            if isNarrow { visibleColumns = isShown ? .detailOnly : .all }
        }
        .onChange(of: visibleColumns) { _, columns in
            if isNarrow, columns != .detailOnly { showsInspector = false }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Import Fonts", systemImage: "square.and.arrow.down") { importing = true }
                .help("Import .ttf or .otf files into this app only")
            if details == nil, current != .loadable {
                Picker("View", selection: $layout) {
                    Label("List", systemImage: "list.bullet").tag(FontLibraryLayout.list)
                    Label("Grid", systemImage: "square.grid.2x2").tag(FontLibraryLayout.grid)
                }
                .pickerStyle(.segmented)
            }
            Button("Inspector", systemImage: "sidebar.right") { showsInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help(showsInspector ? "Hide Inspector" : "Show Inspector")
        }
    }

    private var sidebar: some View {
        List(selection: $section) {
            Section("Library") {
                row(.all, "square.stack")
                row(.library, "square.and.arrow.down")
                row(.system, "desktopcomputer")
                row(.google, "globe")
                if loadable?.isAvailable == true { row(.loadable, "arrow.down.circle") }
            }
            Section("Shortcuts") {
                row(.recent, "clock")
                row(.favorites, "star")
            }
            Section("Collections") {
                ForEach(model.organization.collections) { collection in
                    Label(collection.name, systemImage: "folder")
                        .tag(FontLibrarySection.collection(collection.id))
                        .contextMenu {
                            Button("Rename…") {
                                collectionName = collection.name
                                naming = .rename(collection.id)
                            }
                            Button("Delete Collection", role: .destructive) {
                                if section == .collection(collection.id) { section = .library }
                                model.deleteCollection(collection.id)
                            }
                        }
                }
                Button("New Collection", systemImage: "plus") {
                    collectionName = ""
                    naming = .new
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("font-library.new-collection")
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 185, ideal: 225, max: 280)
    }

    private func row(_ section: FontLibrarySection, _ image: String) -> some View {
        Label(section.title, systemImage: image).tag(section)
    }

    // MARK: Middle

    @ViewBuilder private var detail: some View {
        if let details {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    Button("Back to Font Library", systemImage: "chevron.left") { self.details = nil }
                        .labelStyle(.iconOnly)
                        .help("Back to Font Library")
                        .accessibilityIdentifier("font-library.back")
                    Text(details).font(.largeTitle.weight(.semibold)).lineLimit(1)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                if model.faces(of: details).isEmpty {
                    FontFamilyDetailView(family: details, systemFaces: SystemFonts.faces(of: details), model: model)
                } else {
                    FontFamilyDetailView(family: details, model: model)
                }
            }
            .id(details)
        } else {
            browser
        }
    }

    private var browser: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.largeTitle.weight(.semibold))
                    Text(current.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if current.listsFamilies {
                    Text("\(items.count) \(items.count == 1 ? "family" : "families")")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if current != .loadable, current != .recent {
                    Picker("Sort Fonts", selection: $sort) {
                        ForEach(FontLibrarySort.allCases, id: \.self) { sort in
                            Text(sort == .newest && current == .google ? "Recently Updated" : sort.rawValue).tag(sort)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)

            switch current {
            case .google:
                GoogleFontsPane(
                    model: model, search: search, layout: layout, newestFirst: sort == .newest, selection: $selection,
                    openDetails: { details = $0 })
            case .loadable:
                if let loadable { LoadableFontsPane(model: loadable, search: search, selection: $selection) }
            default: families
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(title)
    }

    @ViewBuilder private var families: some View {
        let items = self.items
        if items.isEmpty {
            ContentUnavailableView {
                Label("No Fonts Here", systemImage: "textformat")
            } description: {
                Text(search.isEmpty ? emptyHint : "No family matches your search.")
            } actions: {
                if search.isEmpty, current == .library || current == .recent {
                    Button("Import Font Files…") { importing = true }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            FontTiles(items: items, layout: layout) { item in
                tile(item)
            }
        }
    }

    private var emptyHint: String {
        switch current {
        case .favorites: "Mark a font with the star in the inspector to find it here."
        case .collection: "Add fonts with “Add to Collection” in a font’s context menu."
        default: "Import .ttf or .otf files, or download from Google Fonts."
        }
    }

    private func tile(_ item: FontLibraryItem) -> some View {
        FontTile(
            layout: layout, isSelected: selection == item.id, name: item.name, detail: summary(item),
            select: {
                selection = item.id
                if !isNarrow { showsInspector = true }
            },
            open: { details = item.name }
        ) {
            FontSample(name: item.isManaged ? item.sample?.postScriptName : item.name, isManaged: item.isManaged)
        } accessory: {
            if model.isFavorite(item.faces) {
                Image(systemName: "star.fill").foregroundStyle(.yellow).accessibilityLabel("Favorite")
            }
        }
        .contextMenu { actions(item) }
    }

    private func summary(_ item: FontLibraryItem) -> String {
        guard item.isManaged else { return "macOS" }
        return "\(item.faces.count) style\(item.faces.count == 1 ? "" : "s") · \(source(of: item))"
    }

    private func source(of item: FontLibraryItem) -> String {
        guard let face = item.faces.first else { return "macOS" }
        if let loadable, loadable.isLoaded(face) { return loadable.origin }
        return model.receipt(for: face) == nil ? "Imported" : "Google Fonts"
    }

    @ViewBuilder private func actions(_ item: FontLibraryItem) -> some View {
        Button("Show Details", systemImage: "character.book.closed") { details = item.name }
        if item.isManaged {
            let isFavorite = model.isFavorite(item.faces)
            Button(
                isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "star.slash" : "star"
            ) { model.setFavorite(!isFavorite, for: item.faces) }
            if !model.organization.collections.isEmpty {
                Menu("Add to Collection") {
                    ForEach(model.organization.collections) { collection in
                        Button(collection.name) { model.add(item.faces, toCollection: collection.id) }
                    }
                }
            }
            if case .collection(let id) = current {
                Button("Remove from Collection") { model.remove(item.faces, fromCollection: id) }
            }
            Divider()
            Button("Remove from Library…", systemImage: "trash", role: .destructive) { removing = item }
        }
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        if current == .google, details == nil {
            if let family = model.catalog.first(where: { GoogleFontsPane.id($0) == selection }) {
                GoogleFontInspector(family: family, model: model, openDetails: { details = family.family })
                    .id(family.id)
            } else {
                placeholder("Choose a family to see its styles and license.")
            }
        } else if current == .loadable, details == nil {
            if let loadable, let pack = loadable.packs.first(where: { LoadableFontsPane.id($0) == selection }) {
                LoadableFontInspector(model: loadable, pack: pack).id(pack.id)
            } else {
                placeholder("Choose a family to see its size and license before you load it.")
            }
        } else if let item = shownItem {
            FontFamilyInspector(
                item: item, model: model, source: source(of: item),
                loadedLicense: item.faces.first.flatMap { face in
                    loadable?.pack(for: face).flatMap { loadable?.licenseText(of: $0) }
                },
                note: note, openDetails: details == nil ? { details = item.name } : nil,
                remove: { removing = item }
            )
            .id(item.id)
        } else {
            placeholder("Choose a family to see its styles and where it comes from.")
        }
    }

    /// The family in the inspector: the one whose details are open, or the
    /// selected one.
    private var shownItem: FontLibraryItem? {
        guard let details else { return selectedItem }
        return (libraryItems + systemItems).first { $0.name == details }
    }

    private func placeholder(_ text: String) -> some View {
        ContentUnavailableView("Select a Font", systemImage: "textformat", description: Text(text))
    }

    // MARK: Actions

    private func importFiles(_ urls: [URL]) {
        let added = model.importFiles(urls)
        if let first = added.first {
            section = .library
            // After the change of section, which clears the selection.
            Task { selection = FontLibraryItem.id(first.familyName, .library) }
        } else if model.failure == nil {
            notice = "These fonts are already in the library."
        }
    }

    private func saveCollection(_ naming: CollectionNaming?) {
        switch naming {
        case .new:
            if let collection = model.createCollection(named: collectionName) { section = .collection(collection.id) }
        case .rename(let id): model.renameCollection(id, to: collectionName)
        case nil: break
        }
    }

    private func remove(_ item: FontLibraryItem) {
        details = nil
        guard let loadable else {
            model.remove(item.faces)
            return
        }
        // Loaded families give their files back too.
        let packs = loadable.packs.filter { pack in item.faces.contains { loadable.pack(for: $0)?.id == pack.id } }
        Task {
            for pack in packs {
                do { try await loadable.remove(pack) } catch { notice = error.localizedDescription }
            }
            let left = Set(model.faces.map(\.id))
            model.remove(item.faces.filter { left.contains($0.id) })
        }
    }
}

/// The fonts macOS has.
enum SystemFonts {
    @MainActor
    static func faces(of family: String) -> [FontDetailFace] {
        let members = NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []
        return members.compactMap { member -> FontDetailFace? in
            guard member.count >= 2, let name = member[0] as? String, let style = member[1] as? String, !name.isEmpty
            else { return nil }
            return FontDetailFace(
                id: "system:\(name)", family: family, postScriptName: name, style: style, localURL: nil, sha256: nil)
        }
        .sorted { $0.style.localizedStandardCompare($1.style) == .orderedAscending }
    }
}
#endif
