// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import DocumentStyleTokens
import DocumentStyles
import SwiftUI

/// A mesh gradient as it is drawn.
public struct MeshView: View {
    private let mesh: StudioMesh

    public init(_ mesh: StudioMesh) { self.mesh = mesh }

    public var body: some View {
        // Another number of points would stop the program.
        if mesh.points.count == 9 {
            MeshGradient(
                width: 3, height: 3,
                points: mesh.points.map { SIMD2<Float>(Float($0.x), Float($0.y)) },
                colors: mesh.points.map { Color(themeHex: $0.color) },
                background: Color(themeHex: mesh.background), smoothsColors: mesh.smoothsColors)
        } else {
            Color(themeHex: mesh.background)
        }
    }
}

/// Edits a 3×3 mesh gradient. Corners stay, points on an edge move along it, and a move that would
/// fold the mesh is refused. Sliders move the selected point without a pointer.
///
/// A theme has no field for a mesh, so Style Studio doesn't offer this editor. It is for apps that keep
/// such backgrounds themselves.
public struct MeshEditor: View {
    @Binding private var mesh: StudioMesh
    private let page: String
    private let onEditingChanged: (Bool) -> Void
    @State private var selection = 4
    @State private var palette = "categorical.muted"

    /// - Parameters:
    ///   - page: The color behind the mesh for presets and generated meshes, `#RRGGBB`.
    ///   - onEditingChanged: `true` when a drag starts and `false` when it ends, so that the host can
    ///     record one undo step for the whole drag.
    public init(_ mesh: Binding<StudioMesh>, page: String = "#FFFFFF", onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        _mesh = mesh
        self.page = page
        self.onEditingChanged = onEditingChanged
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MeshCanvas(mesh: $mesh, selection: $selection, onEditingChanged: onEditingChanged)
                .frame(minHeight: 240)
            if mesh.points.indices.contains(selection), mesh.points.count == 9 { point }
            Divider()
            HStack {
                Text("Background")
                Spacer()
                HexColorField(label: "Background", hex: mesh.background, identifier: "mesh.background") { mesh.background = $0 }
            }
            Toggle("Smooth Colors", isOn: $mesh.smoothsColors).accessibilityIdentifier("mesh.smooth")
            Button("Reset Positions") { mesh.resetPositions() }.accessibilityIdentifier("mesh.reset")
            if let presets = ColorPresets.bundled { sources(presets) }
        }
    }

    @ViewBuilder private var point: some View {
        let moves = StudioMesh.moves(selection)
        HStack {
            Text(StudioMesh.names[selection])
            Spacer()
            HexColorField(label: "\(StudioMesh.names[selection]) color", hex: mesh.points[selection].color, identifier: "mesh.color") {
                mesh.points[selection].color = $0
            }
        }
        AmountSlider(label: "X", value: coordinate(\.x), range: 0...1, onEditingChanged: onEditingChanged).disabled(!moves.x)
        AmountSlider(label: "Y", value: coordinate(\.y), range: 0...1, onEditingChanged: onEditingChanged).disabled(!moves.y)
    }

    private func coordinate(_ axis: WritableKeyPath<StudioMesh.Point, Double>) -> Binding<Double> {
        Binding(get: { mesh.points[selection][keyPath: axis] }, set: { value in
            var point = mesh.points[selection]
            point[keyPath: axis] = value
            mesh.movePoint(selection, x: point.x, y: point.y)
        })
    }

    private func sources(_ presets: ColorPresets) -> some View {
        HStack {
            Menu("Presets") {
                ForEach(presets.meshes) { preset in
                    Button(preset.title) { if let next = try? presets.mesh(preset.id, page: page) { mesh = next } }
                }
            }
            .fixedSize()
            .accessibilityIdentifier("mesh.presets")
            Spacer(minLength: 8)
            Picker("Palette", selection: $palette) {
                ForEach(presets.palettes) { Text($0.title).tag($0.id) }
            }
            .frame(maxWidth: 260)
            .accessibilityLabel("Palette")
            .accessibilityIdentifier("mesh.palette")
            Button("Generate") {
                let seed = UInt32.random(in: 1...UInt32.max)
                if let next = try? presets.mesh(seed: seed, palette: palette, page: page) { mesh = next }
            }
            .help("A new mesh with the colors of this palette")
            .accessibilityIdentifier("mesh.generate")
        }
    }
}

/// The mesh with its grid and a handle for each point.
private struct MeshCanvas: View {
    @Binding var mesh: StudioMesh
    @Binding var selection: Int
    let onEditingChanged: (Bool) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                MeshView(mesh)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                grid(proxy.size)
                    .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ForEach(mesh.points.indices, id: \.self) { index in
                    handle(index)
                        .position(place(index, proxy.size))
                        .gesture(drag(index, proxy.size))
                }
            }
            .coordinateSpace(.named("mesh"))
        }
        .padding(12)
    }

    private func place(_ index: Int, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width * mesh.points[index].x, y: size.height * mesh.points[index].y)
    }

    private func grid(_ size: CGSize) -> Path {
        Path { path in
            guard mesh.points.count == 9 else { return }
            for line in [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8]] {
                path.addLines(line.map { place($0, size) })
            }
        }
    }

    private func handle(_ index: Int) -> some View {
        ColorHandle(color: mesh.points[index].color, selected: index == selection)
            .onTapGesture { selection = index }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(StudioMesh.names.indices.contains(index) ? StudioMesh.names[index] : "Point \(index + 1)")
            .accessibilityValue(mesh.points[index].color)
            .accessibilityAddTraits(index == selection ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = index }
    }

    private func drag(_ index: Int, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("mesh"))
            .onChanged { value in
                if !dragging {
                    dragging = true
                    selection = index
                    onEditingChanged(true)
                }
                mesh.movePoint(index, x: value.location.x / max(1, size.width), y: value.location.y / max(1, size.height))
            }
            .onEnded { _ in
                dragging = false
                onEditingChanged(false)
            }
    }
}
#endif
