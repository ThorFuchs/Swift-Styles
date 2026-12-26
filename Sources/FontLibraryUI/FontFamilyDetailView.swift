// Adapted from Swift-DocStudio with generic examples and terminology.
#if canImport(SwiftUI)
import FontLibrary
import SwiftUI

/// The sections of a family's detail.
enum FontDetailTab: String, CaseIterable {
    case overview = "Overview"
    case glyphs = "Glyphs"
    case styles = "Styles"
    case metrics = "Metrics"
    case languages = "Languages"
    case license = "License"
}

/// A family of the library, or one the system has, in detail: a specimen, its faces, and for the
/// chosen face its glyphs by Unicode block, metrics, languages and license.
public struct FontFamilyDetailView: View {
    let family: String
    let model: FontLibraryModel
    /// The faces of a system family; `nil` for a family of the library.
    private let systemFaces: [FontDetailFace]?

    @State private var activeFaceID: String?
    @State private var snapshot: FontDetailSnapshot?
    @State private var loading = false
    @State private var error: String?
    @State private var tab = FontDetailTab.overview
    @State private var specimen = "The quick brown fox jumps over the lazy dog."
    @State private var specimenSize = 40.0
    @State private var selectedScalar: UInt32?

    public init(family: String, model: FontLibraryModel) {
        self.family = family
        self.model = model
        self.systemFaces = nil
    }

    /// The details of a family that isn't in the library.
    init(family: String, systemFaces: [FontDetailFace], model: FontLibraryModel) {
        self.family = family
        self.model = model
        self.systemFaces = systemFaces
    }

    private var faces: [FontDetailFace] {
        if let systemFaces { return systemFaces }
        guard let store = model.store else { return [] }
        return FontDetailFace.libraryFaces(family: family, in: model.faces, store: store)
    }

    private var selectedFace: FontDetailFace? {
        faces.first { $0.id == activeFaceID } ?? faces.first
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                #if os(macOS)
                // Segments don't shrink on macOS. Beside the inspector there may be no room for six.
                ViewThatFits(in: .horizontal) {
                    sections.pickerStyle(.segmented).fixedSize()
                    sections.pickerStyle(.menu).fixedSize()
                }
                #else
                sections.pickerStyle(.segmented)
                #endif
                if let face = selectedFace {
                    hero(face)
                    faceStrip
                    if loading {
                        ProgressView("Analyzing the font…").frame(maxWidth: .infinity, minHeight: 160)
                    } else if let error {
                        ContentUnavailableView(
                            "Analysis Unavailable", systemImage: "exclamationmark.triangle",
                            description: Text(error)
                        )
                        .frame(maxWidth: .infinity, minHeight: 180)
                    } else if let snapshot {
                        switch tab {
                        case .overview: overview(face, snapshot)
                        case .glyphs:
                            FontGlyphExplorer(face: face, snapshot: snapshot, selectedScalar: $selectedScalar)
                        case .styles: styles(face)
                        case .metrics: metrics(snapshot)
                        case .languages: languages(snapshot)
                        case .license: license(face)
                        }
                    }
                } else {
                    ContentUnavailableView(
                        "No Faces", systemImage: "textformat",
                        description: Text("This family has no font file in the library.")
                    )
                }
            }
            .padding(20)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .navigationTitle(family)
        .task(id: family) {
            if let first = faces.first { await select(first) }
        }
        .onChange(of: faces.map(\.id)) { _, ids in
            guard let first = faces.first, !ids.contains(activeFaceID ?? "") else { return }
            Task { await select(first) }
        }
    }

    private var sections: some View {
        Picker("Section", selection: $tab) {
            ForEach(FontDetailTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden()
    }

    private func select(_ face: FontDetailFace) async {
        activeFaceID = face.id
        selectedScalar = nil
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await FontDetailAnalyzer.analyze(face)
            guard activeFaceID == face.id else { return }
            snapshot = result
        } catch {
            snapshot = nil
            self.error = error.localizedDescription
        }
    }

    private func hero(_ face: FontDetailFace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(specimen.isEmpty ? "Aa" : specimen)
                .font(.custom(face.postScriptName, size: specimenSize))
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 145, alignment: .center)
                .padding(13)
                .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 15))
                .accessibilityLabel("Specimen in \(face.postScriptName)")
            HStack(spacing: 9) {
                TextField("Preview sentence", text: $specimen)
                    .textFieldStyle(.roundedBorder)
                Slider(value: $specimenSize, in: 12...72, step: 2)
                    .frame(width: 125)
                Text("\(Int(specimenSize)) pt")
                    .font(.caption.monospacedDigit())
                    .frame(width: 42)
            }
        }
    }

    private var faceStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 9) {
                ForEach(faces) { face in
                    Button {
                        Task { await select(face) }
                    } label: {
                        VStack(spacing: 7) {
                            Text("Aa").font(.custom(face.postScriptName, size: 31)).lineLimit(1)
                            Text(face.style).font(.caption).lineLimit(1)
                        }
                        .frame(width: 112, height: 90)
                        .background(
                            selectedFace?.id == face.id ? Color.accentColor.opacity(0.13) : Color.tileBackground,
                            in: RoundedRectangle(cornerRadius: 11)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 11)
                                .strokeBorder(
                                    selectedFace?.id == face.id ? Color.accentColor : Color.primary.opacity(0.08))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Inspect \(face.style)")
                }
            }
            .padding(.vertical, 3)
        }
        .scrollIndicators(.hidden)
    }

    private func overview(_ face: FontDetailFace, _ snapshot: FontDetailSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                summaryMetric(snapshot.encodedScalarCount.formatted(), caption: "Unicode characters")
                summaryMetric(snapshot.totalGlyphCount.formatted(), caption: "Glyphs in the font")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Sizes").font(.headline)
                ForEach([48.0, 36, 24, 18, 14, 12], id: \.self) { size in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("\(Int(size)) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                        Text("The quick brown fox jumps over the lazy dog.")
                            .font(.custom(face.postScriptName, size: size))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Divider()
                }
            }
            .padding(16)
            .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 12))
            Text(
                "Unicode characters are those the font maps directly. The font may hold more glyphs, "
                    + "such as ligatures and alternates, that have no character of their own."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func summaryMetric(_ number: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(number).font(.title2.monospacedDigit().weight(.semibold))
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    private func styles(_ face: FontDetailFace) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(faces) { available in
                HStack(spacing: 15) {
                    Text("Aa")
                        .font(.custom(available.postScriptName, size: 30))
                        .frame(width: 80, height: 60)
                        .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(available.style).font(.headline)
                        Text(available.postScriptName).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if available.id == face.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { Task { await select(available) } }
                .contextMenu {
                    if available.isManaged {
                        Button("Remove Style", role: .destructive) {
                            model.remove(model.faces.filter { $0.id == available.id })
                        }
                    }
                }
                Divider()
            }
        }
    }

    private func metrics(_ snapshot: FontDetailSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Values from Core Text for the chosen face.")
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Units per em", value: "\(snapshot.unitsPerEm)")
            LabeledContent("Ascent", value: snapshot.ascent.formatted(.number.precision(.fractionLength(2))))
            LabeledContent("Descent", value: snapshot.descent.formatted(.number.precision(.fractionLength(2))))
            LabeledContent("Leading", value: snapshot.leading.formatted(.number.precision(.fractionLength(2))))
            LabeledContent("X-height", value: snapshot.xHeight.formatted(.number.precision(.fractionLength(2))))
            LabeledContent("Cap height", value: snapshot.capHeight.formatted(.number.precision(.fractionLength(2))))
        }
        .padding(17)
        .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 13))
    }

    private func languages(_ snapshot: FontDetailSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                "Languages Core Text reports for the face. They don’t guarantee that every character of a "
                    + "language has a glyph."
            )
            .font(.caption).foregroundStyle(.secondary)
            if snapshot.supportedLanguages.isEmpty {
                Text("No languages reported.").foregroundStyle(.secondary)
            } else {
                Text(snapshot.supportedLanguages.joined(separator: "  "))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
        }
    }

    private func license(_ face: FontDetailFace) -> some View {
        let record = model.faces.first { $0.id == face.id }
        return VStack(alignment: .leading, spacing: 10) {
            if let record {
                LabeledContent("License", value: record.licenseStatus)
                LabeledContent("Imported from", value: record.originalFileName)
            }
            LabeledContent("PostScript name", value: face.postScriptName)
            if let digest = face.sha256 {
                Text("SHA-256").font(.caption).foregroundStyle(.secondary)
                Text(digest).font(.caption2.monospaced()).textSelection(.enabled)
            }
            if let record, let text = model.licenseText(for: record) {
                Divider()
                OfficialLicenseLink(receipt: model.receipt(for: record))
                Text(text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("Check the font’s license before you embed it in documents you share.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// The count of characters of a font in a Unicode block.
private struct UnicodeBlockCount: Identifiable {
    let block: FontUnicodeBlock
    let count: Int
    var id: String { block.id }
}

/// The characters of a face by Unicode block, with search and the details
/// of the chosen character.
private struct FontGlyphExplorer: View {
    let face: FontDetailFace
    let snapshot: FontDetailSnapshot
    @Binding var selectedScalar: UInt32?

    @State private var blockName = FontGlyphExplorer.allCharacters
    @State private var search = ""
    @State private var pageSize = 768
    @State private var matching: [UInt32] = []
    @State private var filtering = false

    private static let allCharacters = "All Characters"

    private var filterKey: String { "\(snapshot.faceID)|\(blockName)|\(search)" }

    private var blocks: [UnicodeBlockCount] {
        FontUnicodeBlocks.all.compactMap { block in
            let count = count(in: block)
            return count > 0 ? UnicodeBlockCount(block: block, count: count) : nil
        }
    }

    /// Covered scalars are sorted, so a binary search counts a block.
    private func count(in block: FontUnicodeBlock) -> Int {
        let scalars = snapshot.coveredScalars
        func lowerBound(_ needle: UInt32) -> Int {
            var low = 0
            var high = scalars.count
            while low < high {
                let middle = (low + high) / 2
                if scalars[middle] < needle { low = middle + 1 } else { high = middle }
            }
            return low
        }
        return lowerBound(block.upper + 1) - lowerBound(block.lower)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Search character, name or U+2014", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: search) { pageSize = 768 }
                Picker("Unicode Block", selection: $blockName) {
                    Text(Self.allCharacters).tag(Self.allCharacters)
                    ForEach(blocks) { entry in
                        Text("\(entry.block.name) · \(entry.count)").tag(entry.block.name)
                    }
                }
                .frame(maxWidth: 260)
                .onChange(of: blockName) { pageSize = 768 }
            }
            if let selectedScalar {
                GlyphDetails(scalar: selectedScalar, face: face, snapshot: snapshot)
            }
            if filtering {
                ProgressView("Filtering characters…").frame(maxWidth: .infinity, minHeight: 100)
            } else if matching.isEmpty {
                ContentUnavailableView(
                    "No Matching Characters", systemImage: "character.cursor.ibeam",
                    description: Text("Try another block, character name or U+ code.")
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 64), spacing: 6)], spacing: 6) {
                    ForEach(Array(matching.prefix(pageSize)), id: \.self) { glyphCell($0) }
                }
                if matching.count > pageSize {
                    Button("Show \(min(768, matching.count - pageSize)) More") { pageSize += 768 }
                        .padding(.top, 8)
                }
                Text("\(min(pageSize, matching.count)) of \(matching.count) characters")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("Unicode \(FontUnicodeBlocks.version) blocks.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .task(id: filterKey) { await refilter() }
    }

    private func glyphCell(_ codepoint: UInt32) -> some View {
        Button {
            selectedScalar = codepoint
        } label: {
            Group {
                if let scalar = UnicodeScalar(codepoint), !scalar.properties.isWhitespace,
                    scalar.properties.generalCategory != .control
                {
                    Text(String(scalar))
                        .font(.custom(face.postScriptName, size: 25))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    Image(systemName: "square.dashed").font(.system(size: 16)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 49)
            .background(
                selectedScalar == codepoint ? Color.accentColor.opacity(0.17) : Color.textBackground,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selectedScalar == codepoint ? Color.accentColor : Color.primary.opacity(0.07))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "U+\(String(codepoint, radix: 16).uppercased()), \(FontUnicodeBlocks.scalarName(codepoint) ?? "")")
    }

    private func refilter() async {
        filtering = true
        let codepoints = snapshot.coveredScalars
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let block = FontUnicodeBlocks.all.first { $0.name == blockName }
        let worker = Task.detached(priority: .userInitiated) { () -> [UInt32] in
            var found: [UInt32] = []
            for (index, point) in codepoints.enumerated() {
                if index & 0x07FF == 0 && Task.isCancelled { return [] }
                if let block, !block.contains(point) { continue }
                if !query.isEmpty {
                    let value = "U+" + String(point, radix: 16).uppercased()
                    let name = FontUnicodeBlocks.scalarName(point)?.uppercased() ?? ""
                    let character = UnicodeScalar(point).map { String($0) } ?? ""
                    if !value.contains(query) && !name.contains(query) && !character.uppercased().contains(query) {
                        continue
                    }
                }
                found.append(point)
            }
            return found
        }
        let found = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        matching = found
        filtering = false
    }
}

/// A character of a face: large, with its code, name, block and category.
private struct GlyphDetails: View {
    let scalar: UInt32
    let face: FontDetailFace
    let snapshot: FontDetailSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let character = UnicodeScalar(scalar) {
                Text(String(character))
                    .font(.custom(face.postScriptName, size: 72))
                    .frame(width: 120, height: 120)
                    .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(FontUnicodeBlocks.scalarName(scalar) ?? "Chosen character")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("U+\(String(scalar, radix: 16).uppercased())").font(.headline.monospaced())
                Text(FontUnicodeBlocks.scalarName(scalar) ?? "No Unicode name").font(.subheadline.weight(.medium))
                LabeledContent("Block", value: FontUnicodeBlocks.block(for: scalar))
                LabeledContent("Category", value: FontUnicodeBlocks.generalCategory(scalar) ?? "Unknown")
                if let glyphID = snapshot.glyphID(for: scalar) {
                    LabeledContent("Glyph ID", value: "\(glyphID)")
                }
                Button("Copy Character", systemImage: "doc.on.doc") {
                    if let character = UnicodeScalar(scalar) { copyToPasteboard(String(character)) }
                }
                .buttonStyle(.bordered)
            }
            .font(.callout)
        }
        .padding(12)
        .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}
#endif
