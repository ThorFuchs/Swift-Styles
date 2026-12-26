#if canImport(SwiftUI)
import DocumentStyles
import SwiftUI
import UniformTypeIdentifiers

/// A Page Studio window: the page styles of a library, sample pages of the selected one and its
/// settings.
///
/// Built-in page styles can be looked at and duplicated. Personal ones are edited in a draft that
/// Save writes to the library. Open one view per window, each with its own model.
public struct PageStudioView: View {
    @Bindable private var model: PageStudioModel
    @State private var showInspector = true
    @State private var confirmRevert = false
    @State private var confirmRemove = false
    @State private var importing = false
    @State private var exported: PageStyleFile?

    public init(model: PageStudioModel) { self.model = model }

    public var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                if let message = model.message ?? model.problem {
                    PageStudioBanner(text: message)
                }
                PageStudioPreview(model: model)
            }
            .navigationTitle(model.style.name)
        }
        .inspector(isPresented: $showInspector) {
            PageStudioInspector(model: model)
                .inspectorColumnWidth(min: 340, ideal: 380, max: 460)
        }
        .toolbar { toolbar }
        .confirmationDialog("Discard the edits of “\(model.style.name)”?", isPresented: $confirmRevert) {
            Button("Discard Changes", role: .destructive) { model.revert() }
            Button("Continue Editing", role: .cancel) {}
        } message: {
            Text(model.studio.draft.saved == nil ? "This page style was never saved." : "The saved page style stays as it is.")
        }
        .confirmationDialog("Delete “\(model.style.name)”?", isPresented: $confirmRemove) {
            Button("Delete", role: .destructive) { model.remove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Documents that use this page style will no longer find it. This can’t be undone.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let file): model.importStyle(at: file)
            case .failure(let error): model.show(error)
            }
        }
        .fileExporter(
            isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } }), document: exported,
            contentType: .json, defaultFilename: model.style.name
        ) { result in
            if case .failure(let error) = result { model.show(error) }
        }
    }

    private var sidebar: some View {
        List(selection: Binding(get: { model.studio.selection }, set: { if let id = $0 { model.select(id) } })) {
            Section("Built-in") {
                ForEach(model.studio.styles.filter { $0.origin == .builtin }) { row($0) }
            }
            Section("Personal") {
                let personal = model.studio.styles.filter { $0.origin == .personal }
                ForEach(personal) { row($0) }
                if personal.isEmpty {
                    Text("Duplicate a page style to make your own.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !model.studio.unreadableFiles.isEmpty {
                Section("Can’t Be Read") {
                    ForEach(model.studio.unreadableFiles, id: \.self) { name in
                        Label(name, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 280)
        #endif
    }

    private func row(_ style: PageStyle) -> some View {
        let isEdited = model.studio.hasChanges(style.id)
        return HStack {
            Label(style.name, systemImage: style.sides == .double ? "book.pages" : "doc")
            Spacer()
            if isEdited { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(.secondary) }
        }
        .tag(style.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isEdited ? "\(style.name), edited" : style.name)
        .accessibilityIdentifier("page-studio.style")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.studio.draft.canUndo)
                .help("Undo the last edit of this page style")
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.studio.draft.canRedo)
                .help("Redo the last undone edit")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicate() }
                .keyboardShortcut("d", modifiers: .command)
                .help("Make a page style of your own from this one")
            Button("Import", systemImage: "square.and.arrow.down") { importing = true }
                .help("Add a page style from a file")
            Button("Export", systemImage: "square.and.arrow.up") {
                do { exported = PageStyleFile(data: try model.style.validated().jsonData()) } catch { model.show(error) }
            }
            .disabled(model.problem != nil)
            .help("Save this page style as a file")
            Button("Delete", systemImage: "trash") { confirmRemove = true }
                .disabled(!model.isEditable)
                .help("Delete this page style")
            Picker("Preview Mode", selection: $model.mode) {
                Text("Light").tag(ThemeMode.light)
                Text("Dark").tag(ThemeMode.dark)
            }
            .pickerStyle(.segmented)
            .help("The mode of the sample pages")
        }
        ToolbarItemGroup(placement: .confirmationAction) {
            Button("Revert") { confirmRevert = true }
                .disabled(!model.studio.draft.hasChanges)
                .help("Drop the edits of this page style")
            Button("Save") { model.save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.studio.canSave)
                .help("Save this page style")
            Button("Settings", systemImage: "sidebar.right") { showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Show or hide the settings")
        }
    }
}

private struct PageStudioBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.yellow.opacity(0.18))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("page-studio.message")
    }
}

/// A page style as a file to export.
private struct PageStyleFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: Preview

/// Sample pages, side by side where the paper has two sides.
private struct PageStudioPreview: View {
    let model: PageStudioModel
    @State private var showMargins = true

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let scale = fittingScale(in: proxy.size)
                ScrollView {
                    VStack(spacing: 24) {
                        ForEach(Array(model.spreads.enumerated()), id: \.offset) { _, spread in
                            HStack(alignment: .top, spacing: 1) {
                                ForEach(Array(spread.enumerated()), id: \.offset) { _, page in
                                    if let page {
                                        sheet(page, scale: scale)
                                    } else {
                                        Color.clear.frame(width: (spread.compactMap { $0 }.first?.width ?? 0) * scale, height: 1)
                                    }
                                }
                            }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
            Divider()
            HStack(alignment: .top) {
                Toggle("Show Margins", isOn: $showMargins)
                    .accessibilityLabel("Show Margins")
                    .accessibilityIdentifier("page-studio.show-margins")
                Spacer()
                VStack(alignment: .trailing) {
                    ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, warning in
                        Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
            }
            .padding(10)
        }
    }

    /// Fits a spread in the width, and a page in the height where that isn't too small.
    private func fittingScale(in size: CGSize) -> Double {
        let widths = model.spreads.map { spread in
            let pages = spread.compactMap { $0?.width }
            return pages.reduce(0, +) + Double(spread.count - pages.count) * (pages.first ?? 0)
        }
        let height = model.spreads.first?.compactMap { $0 }.first?.height ?? 1
        let fitting = (size.width - 60) / max(widths.max() ?? 1, 1)
        return max(0.05, min(fitting, max((size.height - 80) / height, 0.45)))
    }

    private func sheet(_ page: PageSketch, scale: Double) -> some View {
        VStack(spacing: 4) {
            Group {
                if let theme = model.resolved?.mode(model.mode) {
                    PageSketchView(page: page, theme: theme, title: model.info.title ?? "", showMargins: showMargins)
                } else {
                    Color.white
                }
            }
            .frame(width: page.width * scale, height: page.height * scale)
            .border(.gray.opacity(0.4), width: 0.5)
            Text(caption(page)).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description(page))
        .accessibilityIdentifier("page-studio.page.\(page.page)")
    }

    private func caption(_ page: PageSketch) -> String {
        let kind =
            switch page.kind {
            case .cover: "Cover"
            case .opener: "Chapter"
            case .text: "Text"
            case .blank: "Empty"
            case .landscape: "Landscape"
            case .index: "Index"
            }
        guard model.style.sides == .double else { return kind }
        return "\(kind) · \(page.isVerso ? "Verso" : "Recto")"
    }

    private func description(_ page: PageSketch) -> String {
        var parts = ["Page \(page.page), \(caption(page))"]
        if let words = page.header?.words, !words.isEmpty { parts.append("header \(words)") }
        if let words = page.footer?.words, !words.isEmpty { parts.append("footer \(words)") }
        if let watermark = page.watermark { parts.append("watermark \(watermark.text)") }
        return parts.joined(separator: ", ")
    }
}

/// One sample page with gray lines for text. The fonts and colors are the theme's.
private struct PageSketchView: View {
    let page: PageSketch
    let theme: ResolvedThemeMode
    let title: String
    let showMargins: Bool

    var body: some View {
        Canvas { context, size in
            let scale = size.width / page.width
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color(page.background.value(in: theme))))
            context.scaleBy(x: scale, y: scale)
            drawWatermark(context)
            if page.kind != .blank { drawText(context) }
            for (band, role, anchor) in [
                (page.header, DocumentStyleRole.pageHeader, UnitPoint.bottom), (page.footer, .pageFooter, .top),
            ] {
                if let band { draw(band, role: role, anchor: anchor, in: context) }
            }
            if showMargins {
                for column in page.columns {
                    context.stroke(
                        Path(rect(column)), with: .color(color(page.foreground.value(in: theme)).opacity(0.35)),
                        style: StrokeStyle(lineWidth: 0.5 / scale, dash: [3 / scale, 3 / scale]))
                }
            }
        }
    }

    private func color(_ value: ThemeColorValue) -> Color { Color(themeHex: value.hex) }

    private func rect(_ frame: PageSketch.Frame) -> CGRect {
        CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }

    private func points(_ role: DocumentStyleRole) -> Double {
        (theme.style(for: role).size ?? theme.style(for: .body).size)?.points ?? 11
    }

    private func font(_ role: DocumentStyleRole, size: Double) -> Font {
        guard let font = theme.style(for: role).font ?? theme.style(for: .body).font, !font.isSystem else {
            return .system(size: size)
        }
        return .custom(font.family, fixedSize: size)
    }

    private func draw(_ band: PageSketch.Band, role: DocumentStyleRole, anchor: UnitPoint, in context: GraphicsContext) {
        guard let first = page.columns.first, let last = page.columns.last else { return }
        let paint = color(theme.style(for: role).foreground ?? theme.muted)
        for (words, x, side) in [
            (band.left, first.x, 0.0), (band.center, (first.x + last.x + last.width) / 2, 0.5),
            (band.right, last.x + last.width, 1.0),
        ] where !words.isEmpty {
            context.draw(
                Text(words).font(font(role, size: points(role))).foregroundStyle(paint),
                at: CGPoint(x: x, y: band.edge), anchor: UnitPoint(x: side, y: anchor.y))
        }
    }

    private func drawWatermark(_ context: GraphicsContext) {
        guard let watermark = page.watermark else { return }
        let role = theme.style(for: .pageWatermark)
        func text(_ size: Double) -> GraphicsContext.ResolvedText {
            context.resolve(
                Text(watermark.text).font(font(.pageWatermark, size: size))
                    .foregroundStyle(color(role.foreground ?? theme.accent)))
        }
        let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let size = role.size?.points ?? 100 * page.width * 0.7 / max(text(100).measure(in: unbounded).width, 1)
        var layer = context
        layer.opacity = watermark.opacity
        layer.translateBy(x: page.width / 2, y: page.height / 2)
        layer.rotate(by: .degrees(-watermark.angle))
        layer.draw(text(size), at: .zero, anchor: .center)
    }

    /// A heading on covers and chapter openers, then lines of text in every column.
    private func drawText(_ context: GraphicsContext) {
        guard let first = page.columns.first else { return }
        let ink = color(page.foreground.value(in: theme))
        let size = points(.body)
        var top = 0.0
        if page.kind == .cover || page.kind == .opener {
            let headline = points(.h1) * (page.kind == .cover ? 1.4 : 1)
            context.draw(
                Text(page.kind == .cover ? title : "Chapter").font(font(.h1, size: headline).bold())
                    .foregroundStyle(ink),
                in: CGRect(x: first.x, y: first.y, width: first.width, height: min(headline * 3, first.height)))
            if page.kind == .cover { return }
            top = headline * 2
        }
        let step = size * max(theme.leading, 1)
        for (index, column) in page.columns.enumerated() {
            var line = 0
            var y = column.y + (index == 0 ? top : 0)
            while y + size * 0.5 <= column.y + column.height {
                let isLast = line % 6 == 5
                context.fill(
                    Path(CGRect(x: column.x, y: y + size * 0.25, width: column.width * (isLast ? 0.55 : 1), height: size * 0.45)),
                    with: .color(ink.opacity(0.16)))
                y += step
                line += 1
            }
        }
    }
}
#endif
