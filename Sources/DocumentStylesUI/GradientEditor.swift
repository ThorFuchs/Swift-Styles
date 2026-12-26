// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import DesignTokensCore
import DocumentStyleTokens
import DocumentStyles
import SwiftUI

// MARK: - Backgrounds of a style

struct FillRow: View {
    let fill: PaletteStudio.Fill
    let mode: ThemeMode

    var body: some View {
        HStack(spacing: 6) {
            FillSwatch(fill: fill, mode: mode).frame(width: 28, height: 18)
            Text(fill.label).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(fill.label), \(fill.end == nil ? "color" : "gradient")")
    }
}

/// A theme gradient runs from left to right.
private struct FillSwatch: View {
    let fill: PaletteStudio.Fill
    let mode: ThemeMode

    var body: some View {
        let start = Color(themeHex: fill.start.swatch?[mode] ?? "#808080")
        let end = fill.end.map { Color(themeHex: $0.swatch?[mode] ?? "#808080") } ?? start
        RoundedRectangle(cornerRadius: 4)
            .fill(LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
    }
}

/// One background of a style: a color or a gradient of two, for each mode.
struct FillEditor: View {
    let model: StyleStudioModel
    let fill: PaletteStudio.Fill

    var body: some View {
        Form {
            Section {
                NameField(name: fill.label, identifier: "fill.name") { name in
                    model.edit { try $0.setFillLabel(fill.id, name) }
                }
                HStack(spacing: 8) {
                    ForEach(ThemeMode.allCases, id: \.self) { FillSample(model: model, fill: fill, mode: $0) }
                }
            } header: {
                Text(fill.id)
            } footer: {
                Text("The number is the lowest contrast with the text color of the style. Text needs 4.5:1. "
                    + "Choose the background for a role under Styles.")
            }
            Section(fill.end == nil ? "Color" : "Left") {
                TokenColorEditor(model: model, path: fill.start.token)
            }
            if let end = fill.end {
                Section("Right") { TokenColorEditor(model: model, path: end.token) }
            }
            Section { actions }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var actions: some View {
        Toggle("Gradient", isOn: Binding(get: { fill.end != nil }, set: { setGradient($0) }))
            .accessibilityLabel("Gradient")
            .accessibilityIdentifier("fill.gradient")
        Button("Swap Left and Right") { model.edit { try $0.reverseFill(fill.id) } }
            .disabled(fill.end == nil)
            .accessibilityIdentifier("fill.reverse")
        if let presets = ColorPresets.bundled {
            Menu("Use the Ends of a Preset") {
                ForEach(presets.gradients) { preset in Button(preset.title) { use(preset.gradient) } }
            }
            .help("Takes the first and the last color of a gradient from Swift-Color, for both modes")
            .accessibilityIdentifier("fill.preset")
        }
        Button("Remove Background", role: .destructive) { model.edit { try $0.removeFill(fill.id) } }
            .accessibilityIdentifier("fill.remove")
    }

    /// The new end starts with the page color, so that the gradient fades out.
    private func setGradient(_ on: Bool) {
        model.edit { try $0.setFillEnd(fill.id, on ? model.page : nil) }
    }

    private func use(_ gradient: StudioGradient) {
        guard let first = gradient.stops.first?.color, let last = gradient.stops.last?.color else { return }
        model.edit {
            try $0.replaceFill(fill.id, start: StudioSwatch(light: first, dark: first), end: StudioSwatch(light: last, dark: last))
        }
    }
}

/// Text of the style on the background.
private struct FillSample: View {
    let model: StyleStudioModel
    let fill: PaletteStudio.Fill
    let mode: ThemeMode

    var body: some View {
        let ink = model.preview.compiled?.resolved.mode(mode).ink.hex
        VStack(alignment: .leading, spacing: 4) {
            FillSwatch(fill: fill, mode: mode)
                .frame(height: 56)
                .overlay { if let ink { Text("Sample").foregroundStyle(Color(themeHex: ink)) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(mode == .light ? "Light sample" : "Dark sample")
            HStack {
                Text(mode == .light ? "Light" : "Dark").font(.caption.weight(.semibold))
                Spacer()
                if let ratio = contrast(ink) { ContrastLabel(ratio: ratio, minimum: 4.5, subject: "the text") }
            }
        }
    }

    private func contrast(_ ink: String?) -> Double? {
        guard let ink, let start = fill.start.swatch?[mode] else { return nil }
        guard let end = fill.end?.swatch?[mode] else { return StudioColor.contrast(ink, start) }
        return StudioGradient(colors: [start, end]).contrast(with: ink)
    }
}

// MARK: - Views for any host

/// A gradient as it is drawn.
public struct GradientView: View {
    private let gradient: StudioGradient

    public init(_ gradient: StudioGradient) { self.gradient = gradient }

    private var ramp: Gradient {
        Gradient(stops: gradient.stops.map { .init(color: Color(themeHex: $0.color), location: $0.position) })
    }

    public var body: some View {
        switch gradient.shape {
        case .linear:
            let line = gradient.line
            LinearGradient(gradient: ramp, startPoint: UnitPoint(x: line.start.x, y: line.start.y),
                           endPoint: UnitPoint(x: line.end.x, y: line.end.y))
        case .radial:
            EllipticalGradient(gradient: ramp, center: UnitPoint(x: gradient.centerX, y: gradient.centerY),
                               startRadiusFraction: 0, endRadiusFraction: gradient.radius)
        }
    }
}

/// Edits a gradient with 2 to 6 colors, linear or radial. Stops can be dragged or set with a slider.
///
/// A theme only holds two colors from left to right, so Style Studio doesn't use this editor. It is for
/// apps that keep richer backgrounds themselves.
public struct GradientEditor: View {
    @Binding private var gradient: StudioGradient
    private let onEditingChanged: (Bool) -> Void
    private let preview: (StudioGradient) -> AnyView
    @State private var selection = 0

    /// - Parameter onEditingChanged: `true` when a drag starts and `false` when it ends, so that the
    ///   host can record one undo step for the whole drag.
    public init(_ gradient: Binding<StudioGradient>, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        self.init(gradient, preview: { GradientView($0) }, onEditingChanged: onEditingChanged)
    }

    /// An editor whose picture the host draws. For apps that draw angle or radius by rules of their own:
    /// the preview then shows what the app shows.
    /// Neither closure has a default, so that a call with one closure always means the other initializer.
    public init<Preview: View>(_ gradient: Binding<StudioGradient>, @ViewBuilder preview: @escaping (StudioGradient) -> Preview,
                               onEditingChanged: @escaping (Bool) -> Void) {
        _gradient = gradient
        self.onEditingChanged = onEditingChanged
        self.preview = { AnyView(preview($0)) }
    }

    private var selected: Int { min(max(0, selection), gradient.stops.count - 1) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            preview(gradient)
                .frame(minHeight: 140)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gradient preview")
            GradientStops(gradient: $gradient, selection: $selection, onEditingChanged: onEditingChanged)
                .frame(height: 30)
            if gradient.stops.indices.contains(selected) { stop }
            stopButtons
            Divider()
            geometry
        }
    }

    private var stop: some View {
        HStack(spacing: 10) {
            HexColorField(label: "Color \(selected + 1)", hex: gradient.stops[selected].color, identifier: "gradient.color") {
                gradient.stops[selected].color = $0
            }
            AmountSlider(label: "Position", value: position, range: 0...1, onEditingChanged: onEditingChanged)
                .disabled(selected == 0 || selected == gradient.stops.count - 1)
        }
    }

    private var position: Binding<Double> {
        Binding(get: { gradient.stops[selected].position }, set: { gradient.moveStop(at: selected, to: $0) })
    }

    private var stopButtons: some View {
        HStack {
            Button("Add Color") { if let index = gradient.insertStop() { selection = index } }
                .disabled(gradient.stops.count >= StudioGradient.stopCounts.upperBound)
                .accessibilityIdentifier("gradient.add")
            Button("Remove Color") {
                gradient.removeStop(at: selected)
                selection = max(0, selected - 1)
            }
            .disabled(selected == 0 || selected == gradient.stops.count - 1)
            .accessibilityIdentifier("gradient.remove")
            Button("Reverse") { gradient.reverse() }.accessibilityIdentifier("gradient.reverse")
            Spacer(minLength: 0)
            if let presets = ColorPresets.bundled {
                Menu("Presets") {
                    ForEach(presets.gradients) { preset in
                        Button(preset.title) {
                            gradient = preset.gradient
                            selection = 0
                        }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("gradient.presets")
            }
        }
    }

    @ViewBuilder private var geometry: some View {
        Picker("Shape", selection: $gradient.shape) {
            ForEach(StudioGradient.Shape.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("gradient.shape")
        switch gradient.shape {
        case .linear:
            AmountSlider(label: "Angle", value: $gradient.angle, range: -180...180, unit: "°", onEditingChanged: onEditingChanged)
        case .radial:
            AmountSlider(label: "Center X", value: $gradient.centerX, range: 0...1, onEditingChanged: onEditingChanged)
            AmountSlider(label: "Center Y", value: $gradient.centerY, range: 0...1, onEditingChanged: onEditingChanged)
            AmountSlider(label: "Radius", value: $gradient.radius, range: 0.1...2, onEditingChanged: onEditingChanged)
        }
    }
}

/// The ramp with a handle for each stop.
private struct GradientStops: View {
    @Binding var gradient: StudioGradient
    @Binding var selection: Int
    let onEditingChanged: (Bool) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 24)
            ZStack(alignment: .leading) {
                LinearGradient(gradient: ramp, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 12)
                    .clipShape(Capsule())
                    .padding(.horizontal, 12)
                ForEach(gradient.stops.indices, id: \.self) { index in
                    handle(index)
                        .position(x: 12 + width * gradient.stops[index].position, y: proxy.size.height / 2)
                        .gesture(drag(index, width: width))
                }
            }
            .coordinateSpace(.named("gradient-stops"))
        }
    }

    private var ramp: Gradient {
        Gradient(stops: gradient.stops.map { .init(color: Color(themeHex: $0.color), location: $0.position) })
    }

    private func handle(_ index: Int) -> some View {
        ColorHandle(color: gradient.stops[index].color, selected: index == selection)
            .onTapGesture { selection = index }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Color \(index + 1)")
            .accessibilityValue("\(gradient.stops[index].color) at \(Int(gradient.stops[index].position * 100)) percent")
            .accessibilityAddTraits(index == selection ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = index }
    }

    private func drag(_ index: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("gradient-stops"))
            .onChanged { value in
                if !dragging {
                    dragging = true
                    selection = index
                    onEditingChanged(true)
                }
                gradient.moveStop(at: index, to: Double((value.location.x - 12) / width))
            }
            .onEnded { _ in
                dragging = false
                onEditingChanged(false)
            }
    }
}

/// A round handle in the color it stands for.
struct ColorHandle: View {
    let color: String
    let selected: Bool

    var body: some View {
        Circle()
            .fill(Color(themeHex: color))
            .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2).padding(-2))
            .frame(width: 22, height: 22)
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .contentShape(Circle())
    }
}

/// A slider with its label and value.
struct AmountSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = ""
    let onEditingChanged: (Bool) -> Void

    private var text: String { unit.isEmpty ? String(format: "%.2f", value) : "\(Int(value.rounded()))\(unit)" }

    var body: some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 64, alignment: .leading).accessibilityHidden(true)
            Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                .accessibilityLabel(label)
                .accessibilityValue(text)
            Text(text).font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing).accessibilityHidden(true)
        }
    }
}
#endif
