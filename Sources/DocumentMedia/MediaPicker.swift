// SPDX-License-Identifier: Apache-2.0
// The state of one resource picker in a studio window: category, collection, query, results and the
// selection a document stores. It holds no files and changes nothing until the host stores the chosen
// reference in the document. A style or theme never goes through it.
import Foundation

/// A kind of resource a studio offers, such as stickers or illustrations, and the providers that supply it.
public struct MediaCategory: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// Provider IDs, such as `swift-stickers`. A provider the host hasn't linked is simply absent.
    public var providers: Set<String>

    public init(id: String, title: String, providers: Set<String>) {
        self.id = id
        self.title = title
        self.providers = providers
    }
}

/// One window's picker over a registry. Each window keeps its own picker; the registry is shared.
public struct MediaPicker: Sendable {
    public var registry: MediaRegistry
    public let categories: [MediaCategory]
    /// `nil` shows every category.
    public var category: String?
    /// `nil` shows every collection.
    public var collection: String?
    public var query: String = ""
    /// The motif the window shows as chosen; stored only when the host writes it into the document.
    public private(set) var chosen: MediaReference?

    public init(registry: MediaRegistry, categories: [MediaCategory], chosen: MediaReference? = nil) {
        self.registry = registry
        self.categories = categories
        self.chosen = chosen
    }

    /// The categories with at least one linked provider, for the picker's tabs.
    public var availableCategories: [MediaCategory] {
        categories.filter { !$0.providers.isDisjoint(with: registry.providers.keys) }
    }

    private var providerFilter: Set<String>? {
        category.flatMap { id in categories.first { $0.id == id }?.providers }
    }

    /// The collections of the current category among admitted motifs, sorted.
    public var collections: [String] {
        Set(registry.search("").filter { providerFilter?.contains($0.provider) ?? true }
            .compactMap(\.item.collection)).sorted()
    }

    /// The hits for the current category, collection and query, without reading files.
    public var results: [MediaSearchResult] {
        registry.search(query, collection: collection).filter { providerFilter?.contains($0.provider) ?? true }
    }

    /// Chooses a hit. The reference is pinned to its file; the caller stores it in the document.
    @discardableResult
    public mutating func choose(_ result: MediaSearchResult) -> MediaReference {
        chosen = result.reference
        return result.reference
    }

    public mutating func clear() { chosen = nil }

    /// How the chosen motif resolves now, for the picker's status line.
    public var chosenAvailability: MediaAvailability? { chosen.map { registry.resolve($0).availability } }

    /// The preview of a hit or of the chosen motif.
    public func preview(_ reference: MediaReference) -> MediaResolution { registry.preview(reference) }
}
