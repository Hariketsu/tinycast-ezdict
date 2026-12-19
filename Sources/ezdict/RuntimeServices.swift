import EzdictCore
import Foundation
import TinycastProtocol

/// Request passed to the translation service layer.
struct TranslationRequest: Sendable {
    let query: String
    let from: EzdictLanguage
    let target: EzdictLanguage
    let style: TranslationStyle
    let kind: QueryKind
    let config: EzdictConfig
    let forceCompareAllEngines: Bool

    init(
        query: String,
        from: EzdictLanguage,
        target: EzdictLanguage,
        style: TranslationStyle,
        kind: QueryKind,
        config: EzdictConfig,
        forceCompareAllEngines: Bool = false
    ) {
        self.query = query
        self.from = from
        self.target = target
        self.style = style
        self.kind = kind
        self.config = config
        self.forceCompareAllEngines = forceCompareAllEngines
    }
}

/// Incremental event emitted while translating.
enum TranslationEvent: Sendable {
    case partial(TranslationResult)
    case completed(TranslationResult)
    case failed(EngineSource, String)
}

/// Clean runtime seam wired directly to `feat/core-providers` upon merge.
protocol EzdictRuntimeServices: Sendable {
    func loadConfig(
        preferences: [String: ExtensionWire.Value],
        dataFolder: URL
    ) async -> (config: EzdictConfig, apiKeyPresent: Bool)

    func saveConfig(
        _ config: EzdictConfig,
        apiKey: String?,
        dataFolder: URL
    ) async throws -> Bool

    func testConnection(
        config: EzdictConfig,
        apiKey: String?
    ) async throws -> [String]

    func loadHistory(dataFolder: URL) async -> [HistoryItem]
    func saveHistoryItem(_ item: HistoryItem, dataFolder: URL) async
    func deleteHistoryItem(id: String, dataFolder: URL) async
    func toggleFavorite(id: String, dataFolder: URL) async -> Bool

    func detectLanguage(of text: String) async -> EzdictLanguage
    func classifyQuery(_ text: String) async -> QueryKind
    func hasClipboardImage() async -> Bool

    func translateStream(request: TranslationRequest) -> AsyncStream<TranslationEvent>

    func speak(text: String, language: EzdictLanguage) async
    func stopSpeaking() async
    func openInEudic(text: String) async -> Bool
}

/// Temporary standalone implementation used until `feat/core-providers` merges.
/// Persists only non-secret config and history JSON inside Tinycast's `dataFolder`.
actor DefaultStubServices: EzdictRuntimeServices {
    private var sessionAPIKey: String?
    private var speechProcess: Process?

    private static let configFilename = "config.json"
    private static let historyFilename = "history.json"
    private static let maxHistoryCount = 200

    func loadConfig(
        preferences: [String: ExtensionWire.Value],
        dataFolder: URL
    ) async -> (config: EzdictConfig, apiKeyPresent: Bool) {
        var config = Self.readJSON(EzdictConfig.self, from: dataFolder.appendingPathComponent(Self.configFilename))
            ?? EzdictConfig()

        if case .text(let rawTarget) = preferences["default-target-language"],
           let lang = EzdictLanguage(rawValue: rawTarget) {
            config.primaryTarget = lang
        }
        if case .text(let rawSecond) = preferences["second-language"],
           let lang = EzdictLanguage(rawValue: rawSecond) {
            config.secondTarget = lang
        }
        if case .bool(let enableApple) = preferences["enable-apple-translate"] {
            config.enableAppleTranslate = enableApple
        }

        var hasKey = sessionAPIKey != nil && !(sessionAPIKey?.isEmpty ?? true)
        if case .text(let secret) = preferences["llm-api-key"], !secret.isEmpty {
            sessionAPIKey = secret
            hasKey = true
        }
        return (config, hasKey)
    }

    func saveConfig(
        _ config: EzdictConfig,
        apiKey: String?,
        dataFolder: URL
    ) async throws -> Bool {
        try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(config)
        try data.write(to: dataFolder.appendingPathComponent(Self.configFilename), options: .atomic)

        if let apiKey {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                sessionAPIKey = trimmed
            }
        }
        return sessionAPIKey != nil && !(sessionAPIKey?.isEmpty ?? true)
    }

    func testConnection(config: EzdictConfig, apiKey: String?) async throws -> [String] {
        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, URL(string: base) != nil else {
            throw NSError(
                domain: "Ezdict",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "请先填写有效的接口地址"]
            )
        }
        if let model = config.model.isEmpty ? nil : config.model {
            return [model]
        }
        return config.provider.defaultModel.isEmpty ? [] : [config.provider.defaultModel]
    }

    func loadHistory(dataFolder: URL) async -> [HistoryItem] {
        Self.readJSON([HistoryItem].self, from: dataFolder.appendingPathComponent(Self.historyFilename)) ?? []
    }

    func saveHistoryItem(_ item: HistoryItem, dataFolder: URL) async {
        var items = await loadHistory(dataFolder: dataFolder)
        items.removeAll { $0.source == item.source && $0.to == item.to }
        items.insert(item, at: 0)
        if items.count > Self.maxHistoryCount {
            items = Array(items.prefix(Self.maxHistoryCount))
        }
        Self.writeJSON(items, to: dataFolder.appendingPathComponent(Self.historyFilename))
    }

    func deleteHistoryItem(id: String, dataFolder: URL) async {
        var items = await loadHistory(dataFolder: dataFolder)
        items.removeAll { $0.id == id }
        Self.writeJSON(items, to: dataFolder.appendingPathComponent(Self.historyFilename))
    }

    func toggleFavorite(id: String, dataFolder: URL) async -> Bool {
        var items = await loadHistory(dataFolder: dataFolder)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items[index].isFavorite.toggle()
        let updated = items[index].isFavorite
        Self.writeJSON(items, to: dataFolder.appendingPathComponent(Self.historyFilename))
        return updated
    }

    func detectLanguage(of text: String) async -> EzdictLanguage {
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty else { return .auto }

        var cjk = 0
        var kana = 0
        var hangul = 0
        var latin = 0

        for scalar in scalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) {
                kana += 1
            } else if (0xAC00...0xD7AF).contains(v) {
                hangul += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjk += 1
            } else if (0x0041...0x007A).contains(v) || (0x00C0...0x024F).contains(v) {
                latin += 1
            }
        }

        if kana > 0 { return .ja }
        if hangul > 0 { return .ko }
        if cjk > 0 && cjk >= latin / 2 { return .zhHans }
        if latin > 0 { return .en }
        return .auto
    }

    func classifyQuery(_ text: String) async -> QueryKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return .text }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
        if words.count <= 2 && trimmed.count <= 32 {
            let hasSentencePunct = trimmed.contains { "。.!！?？;；".contains($0) }
            if !hasSentencePunct {
                return .word
            }
        }
        return .text
    }

    func hasClipboardImage() async -> Bool {
        false
    }

    nonisolated func translateStream(request: TranslationRequest) -> AsyncStream<TranslationEvent> {
        AsyncStream { continuation in
            let result = TranslationResult(
                engine: .llm,
                engineLabel: request.config.model.isEmpty ? "AI" : request.config.model,
                from: request.from,
                to: request.target,
                text: "",
                note: "翻译引擎接入后将在此显示译文",
                isStreaming: false,
                errorMessage: "翻译服务暂未接入"
            )
            continuation.yield(.completed(result))
            continuation.finish()
        }
    }

    func speak(text: String, language: EzdictLanguage) async {
        await stopSpeaking()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        process.arguments = [trimmed]
        try? process.run()
        speechProcess = process
    }

    func stopSpeaking() async {
        if let process = speechProcess, process.isRunning {
            process.terminate()
        }
        speechProcess = nil
    }

    func openInEudic(text: String) async -> Bool {
        false
    }

    private static func readJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
