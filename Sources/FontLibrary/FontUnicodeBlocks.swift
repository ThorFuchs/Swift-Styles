import Foundation

/// A Unicode block, such as `Basic Latin`.
public struct FontUnicodeBlock: Identifiable, Hashable, Sendable {
    public let lower: UInt32
    public let upper: UInt32
    public let name: String

    public init(lower: UInt32, upper: UInt32, name: String) {
        self.lower = lower
        self.upper = upper
        self.name = name
    }

    public var id: String { name }

    public func contains(_ scalar: UInt32) -> Bool {
        scalar >= lower && scalar <= upper
    }
}

/// The Unicode blocks, from the Unicode 18.0.0 `Blocks.txt` shipped with the
/// package with its copyright header intact. Scalar names and categories come
/// from Swift's own Unicode data.
public enum FontUnicodeBlocks {
    public static let version = "18.0.0"

    /// The blocks in `Blocks.txt` text, sorted by start.
    public static func parse(_ text: String) -> [FontUnicodeBlock] {
        var blocks: [FontUnicodeBlock] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let fields = line.split(separator: ";", maxSplits: 1)
            guard fields.count == 2 else { continue }
            let ends = fields[0].split(separator: ".", omittingEmptySubsequences: true)
            guard ends.count == 2,
                let lower = UInt32(ends[0], radix: 16),
                let upper = UInt32(ends[1], radix: 16),
                lower <= upper, upper <= 0x10FFFF
            else { continue }
            let name = fields[1].trimmingCharacters(in: .whitespaces)
            blocks.append(.init(lower: lower, upper: upper, name: name))
        }
        return blocks.sorted { $0.lower < $1.lower }
    }

    /// All blocks.
    public static let all: [FontUnicodeBlock] = {
        guard let url = Bundle.module.url(forResource: "UnicodeBlocks-18.0.0", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return parse(text)
    }()

    /// The name of the scalar's block, or `No Unicode block`.
    public static func block(for scalar: UInt32) -> String {
        var low = 0
        var high = all.count
        while low < high {
            let mid = (low + high) / 2
            if scalar < all[mid].lower {
                high = mid
            } else if scalar > all[mid].upper {
                low = mid + 1
            } else {
                return all[mid].name
            }
        }
        return "No Unicode block"
    }

    /// The scalar's Unicode name, such as `EM DASH`.
    public static func scalarName(_ value: UInt32) -> String? {
        UnicodeScalar(value)?.properties.name
    }

    /// The scalar's general category, such as `dashPunctuation`.
    public static func generalCategory(_ value: UInt32) -> String? {
        guard let scalar = UnicodeScalar(value) else { return nil }
        return String(describing: scalar.properties.generalCategory)
    }
}
