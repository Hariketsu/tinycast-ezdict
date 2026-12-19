import Foundation

/// Persists translation history atomically in `<dataFolder>/history.json` (newest first, capped at 500 items).
public actor HistoryStore {
    public static let maxItems = 500

    public let dataFolder: URL
    public let historyURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var cached: [HistoryItem]?

    public init(dataFolder: URL) {
        self.dataFolder = dataFolder
        self.historyURL = dataFolder.appendingPathComponent("history.json", isDirectory: false)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() -> [HistoryItem] {
        if let cached {
            return cached
        }
        guard let data = try? Data(contentsOf: historyURL),
              let items = try? decoder.decode([HistoryItem].self, from: data)
        else {
            cached = []
            return []
        }
        let sorted = items.sorted { $0.createdAt > $1.createdAt }
        let capped = Array(sorted.prefix(Self.maxItems))
        cached = capped
        return capped
    }

    /// Inserts a history item at the front, deduplicating by trimmed `(source, to)`
    /// while preserving any existing `isFavorite` flag.
    @discardableResult
    public func record(_ item: HistoryItem) -> [HistoryItem] {
        var items = load()
        let trimmedSource = item.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSource.isEmpty else { return items }

        var incoming = item
        incoming.source = trimmedSource

        if let existingIndex = items.firstIndex(where: {
            $0.source.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedSource
                && $0.to == incoming.to
        }) {
            let existing = items.remove(at: existingIndex)
            incoming.isFavorite = existing.isFavorite || incoming.isFavorite
        }

        items.insert(incoming, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        persist(items)
        return items
    }

    @discardableResult
    public func toggleFavorite(id: String) -> [HistoryItem] {
        var items = load()
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return items
        }
        items[index].isFavorite.toggle()
        persist(items)
        return items
    }

    @discardableResult
    public func delete(id: String) -> [HistoryItem] {
        var items = load()
        items.removeAll { $0.id == id }
        persist(items)
        return items
    }

    public func filter(_ filter: HistoryFilter, query: String = "") -> [HistoryItem] {
        let items = load()
        let byFilter: [HistoryItem] = switch filter {
        case .all:
            items
        case .favorites:
            items.filter(\.isFavorite)
        case .ocr:
            items.filter { $0.origin == "ocr" }
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return byFilter }

        return byFilter.filter {
            $0.source.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.result.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    public func clear() {
        persist([])
    }

    private func persist(_ items: [HistoryItem]) {
        cached = items
        do {
            let fm = FileManager.default
            if !fm.fileExists(atPath: dataFolder.path) {
                try fm.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            }
            let data = try encoder.encode(items)
            try data.write(to: historyURL, options: [.atomic])
        } catch {
            // Best-effort local persistence; keep in-memory cache coherent.
        }
    }
}
