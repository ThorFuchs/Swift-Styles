#if canImport(SwiftUI)
import DocumentStyles
import SwiftUI

/// The settings of the selected page style.
struct PageStudioInspector: View {
    @Bindable var model: PageStudioModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings", selection: $model.section) {
                ForEach(PageStudioSection.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("page-studio.section")
            if !model.isEditable {
                HStack {
                    Text("Built-in page styles can’t be changed.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Duplicate to Edit") { model.duplicate() }
                        .accessibilityLabel("Duplicate to Edit")
                        .accessibilityIdentifier("page-studio.duplicate")
                }
                .padding([.horizontal, .bottom], 10)
            }
            Form { sections }
                .formStyle(.grouped)
                .disabled(!model.isEditable)
                // Text fields hold what was typed; another style starts with fields of its own.
                .id(model.studio.selection)
                .environment(model)
        }
    }

    @ViewBuilder private var sections: some View {
        let isDouble = model.style.sides == .double
        switch model.section {
        case .page: PageSettings(model: model)
        case .header:
            RunningTextSettings(
                name: "Header", running: model.binding().header, gap: model.binding().headerGap, model: model)
        case .footer:
            RunningTextSettings(
                name: "Footer", running: model.binding().footer, gap: model.binding().footerGap, model: model)
        case .chapters:
            Section("Chapters") {
                Picker("Start", selection: model.binding().chapterStart) {
                    Text("Without a Page Break").tag(PageChapterStart.running)
                    Text("On a New Page").tag(PageChapterStart.newPage)
                    if isDouble { Text("On a Recto Page").tag(PageChapterStart.recto) }
                }
                .accessibilityLabel("Chapters start")
                .accessibilityIdentifier("page.chapter-start")
            }
            Section("Page Numbers") {
                Picker("Style", selection: model.binding().numbering.style) {
                    Text("1, 2, 3").tag(PageNumbering.Style.arabic)
                    Text("i, ii, iii").tag(PageNumbering.Style.lowerRoman)
                    Text("I, II, III").tag(PageNumbering.Style.upperRoman)
                }
                .accessibilityLabel("Page number style")
                PageNumberField(title: "First Number", value: model.binding().numbering.start.asDouble)
            }
            if model.style.chapterStart != .running {
                VariantSettings(
                    title: "First Page of a Chapter", short: "First Page", variant: model.binding().opener, model: model)
            }
            VariantSettings(title: "Empty Pages", short: "Empty Page", variant: model.binding().blank, model: model)
        case .cover: CoverSettings(model: model)
        }
    }
}

// MARK: Fields

extension Binding where Value: Sendable {
    /// The value inside an optional. Without one it shows the fallback and ignores edits, such as
    /// the last one of a field that is about to disappear.
    @MainActor func unwrapped<Wrapped: Sendable>(_ fallback: Wrapped) -> Binding<Wrapped> where Value == Wrapped? {
        Binding<Wrapped>(
            get: { self.wrappedValue ?? fallback }, set: { if self.wrappedValue != nil { self.wrappedValue = $0 } })
    }

    /// The value in effect. An edit gives the optional a value.
    @MainActor func effective<Wrapped: Sendable>(_ value: Wrapped) -> Binding<Wrapped> where Value == Wrapped? {
        Binding<Wrapped>(get: { self.wrappedValue ?? value }, set: { self.wrappedValue = $0 })
    }

    /// Whether an optional has a value. Switching it on gives it the initial one.
    @MainActor func isPresent<Wrapped: Sendable>(_ initial: Wrapped) -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(
            get: { self.wrappedValue != nil }, set: { self.wrappedValue = $0 ? self.wrappedValue ?? initial : nil })
    }
}

extension Binding where Value == Int {
    @MainActor fileprivate var asDouble: Binding<Double> {
        Binding<Double>(
            get: { Double(self.wrappedValue) }, set: { self.wrappedValue = Int(Swift.min(Swift.max($0.rounded(), -1), 1_000_000)) })
    }
}

private struct PageNumberField: View {
    let title: String
    @Binding var value: Double
    var suffix = ""

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number.precision(.fractionLength(0...3)).grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(width: 72)
                    .accessibilityLabel(title)
                if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary).accessibilityHidden(true) }
            }
        }
    }
}

private struct LengthField: View {
    let title: String
    @Binding var length: PageLength

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $length.value, format: .number.precision(.fractionLength(0...3)).grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(width: 72)
                    .accessibilityLabel(title)
                Picker("Unit", selection: Binding(get: { length.unit }, set: { length = length.converted(to: $0) })) {
                    ForEach(PageLength.Unit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Unit of \(title)")
            }
        }
    }
}

private struct PageColorPicker: View {
    let title: String
    @Binding var color: PageColor

    var body: some View {
        Picker(title, selection: $color) {
            ForEach(PageColor.allCases, id: \.self) { Text(Self.title($0)).tag($0) }
        }
        .accessibilityLabel(title)
    }

    static func title(_ color: PageColor) -> String {
        switch color {
        case .paper: "Page"
        case .ink: "Text"
        case .accent: "Accent"
        case .muted: "Secondary Text"
        case .rule: "Rules"
        case .code: "Code Background"
        }
    }
}

private struct MarginFields: View {
    @Binding var margins: PageMargins
    let style: PageStyle

    var body: some View {
        let names = PlaceNames(style)
        LengthField(title: "Top", length: $margins.top)
        LengthField(title: "Bottom", length: $margins.bottom)
        LengthField(title: names.inside, length: $margins.inside)
        LengthField(title: names.outside, length: $margins.outside)
    }
}

/// One side of paper has a left and a right. Two sides have an inside, at the binding, and an outside.
private struct PlaceNames {
    let inside: String
    let outside: String

    init(_ style: PageStyle) {
        switch (style.sides, style.binding) {
        case (.double, _): (inside, outside) = ("Inside", "Outside")
        case (.single, .left): (inside, outside) = ("Left", "Right")
        case (.single, .right): (inside, outside) = ("Right", "Left")
        }
    }
}

// MARK: Page

private struct PageSettings: View {
    let model: PageStudioModel

    private enum Paper: Hashable {
        case named(PagePaper.Name)
        case custom
    }

    private var paper: Binding<Paper> {
        Binding(
            get: { if case .named(let name) = model.style.paper { .named(name) } else { .custom } },
            set: { choice in
                model.edit {
                    switch choice {
                    case .named(let name): $0.paper = .named(name)
                    case .custom: $0.paper = .custom(width: $0.paper.size.width, height: $0.paper.size.height)
                    }
                }
            })
    }

    /// Makes the letters typed in a field one undo step.
    private func typed(_ field: String, _ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { words in model.typing(field) { text.wrappedValue = words } })
    }

    private var customSize: (width: Binding<PageLength>, height: Binding<PageLength>) {
        (
            Binding(
                get: { model.style.paper.size.width },
                set: { width in model.edit { $0.paper = .custom(width: width, height: $0.paper.size.height) } }),
            Binding(
                get: { model.style.paper.size.height },
                set: { height in model.edit { $0.paper = .custom(width: $0.paper.size.width, height: height) } })
        )
    }

    var body: some View {
        let style = model.style
        Section("Page Style") {
            TextField("Name", text: typed("name", model.binding().name))
                .accessibilityLabel("Name")
                .accessibilityIdentifier("page.name")
            TextField("Description", text: typed("summary", model.binding().summary), axis: .vertical)
                .accessibilityLabel("Description")
        }
        Section("Paper") {
            Picker("Size", selection: paper) {
                ForEach(PagePaper.Name.allCases, id: \.self) { Text(Self.title($0)).tag(Paper.named($0)) }
                Text("Custom").tag(Paper.custom)
            }
            .accessibilityLabel("Paper size")
            .accessibilityIdentifier("page.paper")
            if case .custom = style.paper {
                LengthField(title: "Width", length: customSize.width)
                LengthField(title: "Height", length: customSize.height)
            }
            Picker("Orientation", selection: model.binding().orientation) {
                Text("Portrait").tag(PageOrientation.portrait)
                Text("Landscape").tag(PageOrientation.landscape)
            }
            .accessibilityLabel("Orientation")
            Picker("Printed On", selection: Binding(
                get: { style.sides }, set: { sides in model.edit { $0.setSides(sides) } })
            ) {
                Text("One Side").tag(PageSides.single)
                Text("Both Sides").tag(PageSides.double)
            }
            .accessibilityLabel("Printed on")
            .accessibilityIdentifier("page.sides")
            Picker("Binding", selection: model.binding().binding) {
                Text("Left").tag(PageBinding.left)
                Text("Right").tag(PageBinding.right)
            }
            .accessibilityLabel("Binding")
            PageColorPicker(title: "Background", color: model.binding().background)
            LengthField(title: "Bleed", length: model.binding().bleed)
                .help("How far backgrounds go beyond the cut edge, for a print shop")
        }
        Section("Margins") { MarginFields(margins: model.binding().margins, style: style) }
        Section("Columns") {
            Stepper("Columns: \(style.columns.count)", value: model.binding().columns.count, in: 1...6)
                .accessibilityLabel("Columns")
                .accessibilityValue("\(style.columns.count)")
            if style.columns.count > 1 { LengthField(title: "Space Between", length: model.binding().columns.gap) }
        }
        WatermarkSettings(watermark: model.binding().watermark)
        SectionSettings(title: "Landscape Pages", section: .landscape, layout: model.binding().landscape, style: style)
        SectionSettings(title: "Index", section: .index, layout: model.binding().index, style: style)
    }

    private static func title(_ name: PagePaper.Name) -> String {
        switch name {
        case .a3: "A3"
        case .a4: "A4"
        case .a5: "A5"
        case .b5: "B5"
        case .letter: "US Letter"
        case .legal: "US Legal"
        }
    }
}

/// The pages of a part that the document marks as landscape or index.
private struct SectionSettings: View {
    let title: String
    let section: PageSection
    @Binding var layout: PageSectionLayout
    let style: PageStyle

    var body: some View {
        let pages = style.style(of: section)
        let columns = $layout.columns.effective(pages.columns)
        Section(title) {
            Stepper("Columns: \(pages.columns.count)", value: columns.count, in: 1...6)
                .accessibilityLabel("\(title), columns")
                .accessibilityValue("\(pages.columns.count)")
            if pages.columns.count > 1 { LengthField(title: "\(title), Space Between", length: columns.gap) }
            Toggle("Own Margins", isOn: $layout.margins.isPresent(pages.margins))
                .accessibilityLabel("\(title), own margins")
            if layout.margins != nil { MarginFields(margins: $layout.margins.unwrapped(pages.margins), style: style) }
        }
    }
}

private struct WatermarkSettings: View {
    @Binding var watermark: PageWatermark?

    var body: some View {
        Section("Watermark") {
            Toggle("Show a Watermark", isOn: $watermark.isPresent(PageWatermark(text: "Draft")))
                .accessibilityLabel("Show a Watermark")
            if watermark != nil { WatermarkFields(watermark: $watermark.unwrapped(PageWatermark(text: "Draft"))) }
        }
    }
}

private struct WatermarkFields: View {
    @Environment(PageStudioModel.self) private var model
    var name = "Watermark"
    @Binding var watermark: PageWatermark

    var body: some View {
        TextField("Words", text: Binding(
            get: { watermark.text }, set: { words in model.typing("\(name).words") { watermark.text = words } })
        )
        .accessibilityLabel("\(name) words")
        PageNumberField(title: "Angle", value: $watermark.angle, suffix: "°")
        Picker("Strength", selection: $watermark.opacity) {
            ForEach(strengths, id: \.self) { Text($0.formatted(.percent.precision(.fractionLength(0...1)))).tag($0) }
        }
        .accessibilityLabel("Watermark strength")
    }

    private var strengths: [Double] {
        Set([0.05, 0.08, 0.12, 0.2, 0.3, 0.5, watermark.opacity]).sorted()
    }
}

// MARK: Headers and footers

private struct RunningTextSettings: View {
    let name: String
    @Binding var running: PageRunningText?
    @Binding var gap: PageLength
    let model: PageStudioModel

    var body: some View {
        let initial = PageRunningText(PageBand(center: [.pageNumber]))
        Section(name) {
            Toggle("Show a \(name)", isOn: $running.isPresent(initial))
                .accessibilityLabel("Show a \(name)")
                .accessibilityIdentifier("page.show-\(name.lowercased())")
            LengthField(title: "Distance to Text", length: $gap)
        }
        if running != nil {
            RunningTextFields(name: name, running: $running.unwrapped(initial), style: model.style)
        }
    }
}

private struct RunningTextFields: View {
    let name: String
    @Binding var running: PageRunningText
    let style: PageStyle

    var body: some View {
        let isDouble = style.sides == .double
        Section(isDouble && running.verso != nil ? "\(name) on Recto Pages" : "\(name) Content") {
            BandFields(name: name, band: $running.recto, style: style)
            if isDouble {
                Toggle("Different on Verso Pages", isOn: $running.verso.isPresent(running.recto))
                    .accessibilityLabel("\(name) different on verso pages")
            }
        }
        if isDouble, running.verso != nil {
            Section("\(name) on Verso Pages") {
                BandFields(name: "Verso \(name.lowercased())", band: $running.verso.unwrapped(PageBand()), style: style)
            }
        }
    }
}

private struct BandFields: View {
    let name: String
    @Binding var band: PageBand
    let style: PageStyle

    var body: some View {
        let names = PlaceNames(style)
        if style.sides == .single, style.binding == .right {
            PlaceFields(name: name, place: names.outside, contents: $band.outside)
            PlaceFields(name: name, place: "Center", contents: $band.center)
            PlaceFields(name: name, place: names.inside, contents: $band.inside)
        } else {
            PlaceFields(name: name, place: names.inside, contents: $band.inside)
            PlaceFields(name: name, place: "Center", contents: $band.center)
            PlaceFields(name: name, place: names.outside, contents: $band.outside)
        }
    }
}

/// What one place of a header or footer says: parts that follow one another.
private struct PlaceFields: View {
    static let fields: [PageContent] = [
        .documentTitle, .author, .date, .chapterTitle, .sectionTitle, .pageNumber, .pageCount,
    ]

    @Environment(PageStudioModel.self) private var model
    let name: String
    let place: String
    @Binding var contents: [PageContent]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(place)
                Spacer()
                Menu("Add") {
                    ForEach(Self.fields, id: \.self) { field in
                        Button(Self.title(field)) { contents.append(field) }
                    }
                    Divider()
                    Button("Fixed Words") { contents.append(.text(contents.isEmpty ? "Text" : " / ")) }
                }
                .fixedSize()
                .disabled(contents.count >= 8)
                .accessibilityLabel("Add to \(name), \(place)")
            }
            ForEach(Array(contents.enumerated()), id: \.offset) { index, content in
                HStack {
                    if case .text = content {
                        TextField("Words", text: words(index))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Words, \(name), \(place)")
                    } else {
                        Text(Self.title(content)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    if index > 0 {
                        Button("Move Earlier", systemImage: "arrow.up") {
                            guard contents.indices.contains(index) else { return }
                            contents.swapAt(index, index - 1)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Move \(Self.title(content)) earlier in \(name), \(place)")
                    }
                    Button("Remove", systemImage: "minus.circle") {
                        guard contents.indices.contains(index) else { return }
                        contents.remove(at: index)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(Self.title(content)) from \(name), \(place)")
                }
            }
        }
    }

    private func words(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard contents.indices.contains(index), case .text(let words) = contents[index] else { return "" }
                return words
            },
            set: { words in
                guard contents.indices.contains(index), case .text = contents[index] else { return }
                model.typing("\(name).\(place).\(index)") { contents[index] = .text(words) }
            })
    }

    static func title(_ content: PageContent) -> String {
        switch content {
        case .documentTitle: "Document Title"
        case .author: "Author"
        case .date: "Date"
        case .chapterTitle: "Chapter Title"
        case .sectionTitle: "Section Title"
        case .pageNumber: "Page Number"
        case .pageCount: "Page Count"
        case .text(let words): "“\(words)”"
        }
    }
}

// MARK: Kinds of pages

private enum FieldChoice: Hashable { case inherit, remove, own }

private struct VariantSettings: View {
    let title: String
    let short: String
    @Binding var variant: PageVariant
    let model: PageStudioModel

    var body: some View {
        let style = model.style
        let number = PageRunningText(PageBand(center: [.pageNumber]))
        Section(title) {
            choice("Header", $variant.header, initial: style.header ?? number)
            choice("Footer", $variant.footer, initial: style.footer ?? number)
            choice("Watermark", $variant.watermark, initial: style.watermark ?? PageWatermark(text: "Draft"))
            Picker("Background", selection: $variant.background) {
                Text("Same as Other Pages").tag(PageColor?.none)
                ForEach(PageColor.allCases, id: \.self) { Text(PageColorPicker.title($0)).tag(Optional($0)) }
            }
            .accessibilityLabel("\(title), background")
        }
        if case .value = variant.header {
            RunningTextFields(name: "\(short) Header", running: own($variant.header, fallback: number), style: style)
        }
        if case .value = variant.footer {
            RunningTextFields(name: "\(short) Footer", running: own($variant.footer, fallback: number), style: style)
        }
        if case .value = variant.watermark {
            Section("\(short) Watermark") {
                WatermarkFields(
                    name: "\(short) watermark",
                    watermark: own($variant.watermark, fallback: PageWatermark(text: "Draft")))
            }
        }
    }

    private func choice<Value>(
        _ name: String, _ field: Binding<PageField<Value>>, initial: Value
    ) -> some View {
        Picker(name, selection: Binding<FieldChoice>(
            get: {
                switch field.wrappedValue {
                case .inherit: .inherit
                case .remove: .remove
                case .value: .own
                }
            },
            set: {
                switch $0 {
                case .inherit: field.wrappedValue = .inherit
                case .remove: field.wrappedValue = .remove
                case .own:
                    if case .value = field.wrappedValue { return }
                    field.wrappedValue = .value(initial)
                }
            })
        ) {
            Text("Same as Other Pages").tag(FieldChoice.inherit)
            Text("None").tag(FieldChoice.remove)
            Text("Its Own").tag(FieldChoice.own)
        }
        .accessibilityLabel("\(title), \(name.lowercased())")
    }

    private func own<Value>(_ field: Binding<PageField<Value>>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { if case .value(let value) = field.wrappedValue { value } else { fallback } },
            set: { if case .value = field.wrappedValue { field.wrappedValue = .value($0) } })
    }
}

private struct CoverSettings: View {
    let model: PageStudioModel

    var body: some View {
        let style = model.style
        Section {
            PageColorPicker(title: "Background", color: model.binding().cover.background)
            PageColorPicker(title: "Text", color: model.binding().cover.foreground)
            Toggle("Own Margins", isOn: model.binding().cover.margins.isPresent(style.margins))
                .accessibilityLabel("Own Margins")
            if style.cover.margins != nil {
                MarginFields(margins: model.binding().cover.margins.unwrapped(style.margins), style: style)
            }
        } header: {
            Text("Cover")
        } footer: {
            Text("A cover has no header, footer or watermark.")
        }
    }
}
#endif
