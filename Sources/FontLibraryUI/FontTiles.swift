#if os(macOS)
import FontLibrary
import SwiftUI

/// Families as rows or as a grid of cards.
struct FontTiles<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    let layout: FontLibraryLayout
    @ViewBuilder let tile: (Item) -> Tile

    var body: some View {
        ScrollView {
            Group {
                switch layout {
                case .list:
                    LazyVStack(spacing: 6) { ForEach(items) { tile($0) } }
                case .grid:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(items) { tile($0) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .scrollContentBackground(.hidden)
    }
}

/// A family as a row or a card: a sample, its name, a detail and an
/// accessory such as a button. A double click opens it.
struct FontTile<Sample: View, Accessory: View>: View {
    let layout: FontLibraryLayout
    let isSelected: Bool
    let name: String
    let detail: String
    /// The sample's width in a row.
    var sampleWidth: CGFloat = 72
    let select: () -> Void
    var open: (() -> Void)?
    @ViewBuilder let sample: Sample
    @ViewBuilder let accessory: Accessory

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: layout == .list ? 12 : 14) }

    var body: some View {
        content
            .padding(layout == .list ? 9 : 12)
            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.tileBackground.opacity(0.55), in: shape)
            .overlay { shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08)) }
    }

    @ViewBuilder private var content: some View {
        switch layout {
        case .list:
            HStack(spacing: 12) {
                button {
                    HStack(spacing: 14) {
                        paper.frame(width: sampleWidth, height: 66)
                        texts
                        Spacer(minLength: 6)
                    }
                }
                accessory
            }
        case .grid:
            VStack(alignment: .leading, spacing: 9) {
                button {
                    VStack(alignment: .leading, spacing: 8) {
                        paper.frame(maxWidth: .infinity).frame(height: 90)
                        texts
                    }
                }
                HStack {
                    Spacer(minLength: 0)
                    accessory
                }
                .frame(height: 24)
            }
        }
    }

    private func button(@ViewBuilder label: () -> some View) -> some View {
        Button(action: select) {
            label().frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { open?() })
        .accessibilityLabel("\(name), \(detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var paper: some View {
        sample
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 10))
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.headline).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}

/// “Aa” in a font, or a mark if the font can't be used.
struct FontSample: View {
    /// A PostScript name of the library or a family name of the system.
    let name: String?
    let isManaged: Bool
    var size: CGFloat = 36

    var body: some View {
        if let name, !isManaged || FontPreviewRegistry.isUsable(name) {
            Text("Aa").font(.custom(name, size: size)).lineLimit(1)
        } else {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                .accessibilityLabel("Preview unavailable")
        }
    }
}

/// A sentence in a font that the person can change, with its size.
struct FontSpecimenEditor<Placeholder: View>: View {
    /// The font's name, or `nil` while there is no full font to show.
    let name: String?
    @ViewBuilder let placeholder: Placeholder
    @State private var text = "The quick brown fox jumps over the lazy dog."
    @State private var size = 36.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let name {
                    Text(text.isEmpty ? "Aa" : text)
                        .font(.custom(name, size: size))
                        .lineLimit(4)
                        .minimumScaleFactor(0.65)
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, minHeight: 130)
            .padding(12)
            .background(Color.textBackground, in: RoundedRectangle(cornerRadius: 12))
            if name != nil {
                TextField("Preview text", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Preview text")
                HStack {
                    Slider(value: $size, in: 18...64, step: 2) { Text("Size") }
                        .labelsHidden()
                        .accessibilityLabel("Preview size")
                    Text("\(Int(size)) pt").font(.caption.monospacedDigit())
                }
            }
        }
    }
}
#endif
