import AppKit
import EzdictCore
import Foundation
import TinycastProtocol

/// Production `EzdictRuntimeServices` wiring `EzdictCore` providers, stores, and speech.
actor LiveEzdictServices: EzdictRuntimeServices {
    private var activeDataFolder: URL?
    private var configStore: ConfigStore?
    private var historyStore: HistoryStore?
    private var hostSecretKey: String?

    @MainActor private static let speech = SpeechService()

    private let openAI = OpenAICompatibleClient()
    private let appleTranslate = AppleTranslateService()
    private let youdao = YoudaoDictClient()
    private let bing = BingTranslateClient()

    private func ensureConfigStore(for dataFolder: URL) -> ConfigStore {
        if activeDataFolder == dataFolder, let configStore {
            return configStore
        }
        activeDataFolder = dataFolder
        let config = ConfigStore(dataFolder: dataFolder)
        let history = HistoryStore(dataFolder: dataFolder)
        configStore = config
        historyStore = history
        return config
    }

    private func ensureHistoryStore(for dataFolder: URL) -> HistoryStore {
        if activeDataFolder == dataFolder, let historyStore {
            return historyStore
        }
        activeDataFolder = dataFolder
        let config = ConfigStore(dataFolder: dataFolder)
        let history = HistoryStore(dataFolder: dataFolder)
        configStore = config
        historyStore = history
        return history
    }

    func loadConfig(
        preferences: [String: ExtensionWire.Value],
        dataFolder: URL
    ) async -> (config: EzdictConfig, apiKeyPresent: Bool) {
        let store = ensureConfigStore(for: dataFolder)
        var config = await store.load()

        var stringPrefs: [String: String] = [:]
        if case .text(let target) = preferences["default-target-language"] {
            stringPrefs["default-target-language"] = target
        }
        if case .text(let second) = preferences["second-language"] {
            stringPrefs["second-language"] = second
        }
        if case .bool(let enableApple) = preferences["enable-apple-translate"] {
            stringPrefs["enable-apple-translate"] = enableApple ? "true" : "false"
        }
        config = ConfigStore.mergingHostPreferences(into: config, preferences: stringPrefs)

        if case .text(let secret) = preferences["llm-api-key"], !secret.isEmpty {
            hostSecretKey = secret
        }
        let resolvedKey = ConfigStore.resolveAPIKey(hostSecret: hostSecretKey, config: config)
        return (config, resolvedKey != nil)
    }

    func saveConfig(
        _ config: EzdictConfig,
        apiKey: String?,
        dataFolder: URL
    ) async throws -> Bool {
        let store = ensureConfigStore(for: dataFolder)
        try await store.save(config)

        if let apiKey {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                _ = ConfigStore.writeAPIKey(trimmed, for: config.provider)
            }
        }
        return ConfigStore.resolveAPIKey(hostSecret: hostSecretKey, config: config) != nil
    }

    func testConnection(
        config: EzdictConfig,
        apiKey: String?
    ) async throws -> [String] {
        let effectiveKey: String?
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            effectiveKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            effectiveKey = ConfigStore.resolveAPIKey(hostSecret: hostSecretKey, config: config)
        }

        _ = try await openAI.testConnection(
            baseURL: config.baseURL,
            apiKey: effectiveKey,
            model: config.model
        )
        let models = (try? await openAI.fetchModels(baseURL: config.baseURL, apiKey: effectiveKey)) ?? []
        return models
    }

    func loadHistory(dataFolder: URL) async -> [HistoryItem] {
        let store = ensureHistoryStore(for: dataFolder)
        return await store.load()
    }

    func saveHistoryItem(_ item: HistoryItem, dataFolder: URL) async {
        let store = ensureHistoryStore(for: dataFolder)
        _ = await store.record(item)
    }

    func deleteHistoryItem(id: String, dataFolder: URL) async {
        let store = ensureHistoryStore(for: dataFolder)
        _ = await store.delete(id: id)
    }

    func toggleFavorite(id: String, dataFolder: URL) async -> Bool {
        let store = ensureHistoryStore(for: dataFolder)
        let items = await store.toggleFavorite(id: id)
        return items.first(where: { $0.id == id })?.isFavorite ?? false
    }

    private func currentHostSecret() -> String? {
        hostSecretKey
    }

    func detectLanguage(of text: String) async -> EzdictLanguage {
        LanguageDetector.detect(text)
    }

    func classifyQuery(_ text: String) async -> QueryKind {
        LanguageDetector.isWordQuery(text) ? .word : .text
    }

    func hasClipboardImage() async -> Bool {
        let pb = NSPasteboard.general
        return pb.availableType(from: [.png, .tiff]) != nil
    }

    nonisolated func translateStream(request: TranslationRequest) -> AsyncStream<TranslationEvent> {
        let openAI = self.openAI
        let apple = self.appleTranslate
        let youdao = self.youdao
        let bing = self.bing

        return AsyncStream { continuation in
            let task = Task {
                let hostSecret = await self.currentHostSecret()
                let apiKey = ConfigStore.resolveAPIKey(hostSecret: hostSecret, config: request.config)
                let source = request.from == .auto ? LanguageDetector.detect(request.query) : request.from
                let target = request.target == .auto
                    ? LanguageDetector.resolveTarget(
                        for: source,
                        primary: request.config.primaryTarget,
                        second: request.config.secondTarget
                    )
                    : request.target

                await withTaskGroup(of: Void.self) { group in
                    // Primary: LLM streaming translation / word dictionary
                    group.addTask {
                        let stream = openAI.streamTranslate(
                            request.query,
                            from: source,
                            to: target,
                            kind: request.kind,
                            style: request.style,
                            config: request.config,
                            apiKey: apiKey
                        )
                        var lastResult: TranslationResult?
                        do {
                            for try await partial in stream {
                                if Task.isCancelled { return }
                                lastResult = partial
                                if partial.isStreaming {
                                    continuation.yield(.partial(partial))
                                } else {
                                    continuation.yield(.completed(partial))
                                }
                            }
                            if let lastResult, lastResult.isStreaming {
                                var done = lastResult
                                done.isStreaming = false
                                continuation.yield(.completed(done))
                            }
                        } catch is CancellationError {
                            return
                        } catch {
                            continuation.yield(.failed(.llm, error.localizedDescription))
                        }
                    }

                    // Companion engines for word lookup or explicit multi-engine compare
                    let runCompanions = request.kind == .word || request.forceCompareAllEngines
                    if runCompanions {
                        if request.config.enableYoudaoDict {
                            group.addTask {
                                if let res = await youdao.lookup(request.query, from: source, to: target) {
                                    if !Task.isCancelled {
                                        continuation.yield(.completed(res))
                                    }
                                }
                            }
                        }
                        if request.config.enableAppleTranslate {
                            group.addTask {
                                if let res = await apple.translate(request.query, from: source, to: target) {
                                    if !Task.isCancelled {
                                        continuation.yield(.completed(res))
                                    }
                                }
                            }
                        }
                        if request.config.enableBingTranslate {
                            group.addTask {
                                if let res = await bing.translate(request.query, from: source, to: target) {
                                    if !Task.isCancelled {
                                        continuation.yield(.completed(res))
                                    }
                                }
                            }
                        }
                    }
                }
                continuation.finish()
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    func speak(text: String, language: EzdictLanguage) async {
        await MainActor.run {
            Self.speech.speak(text, language: language)
        }
    }

    func stopSpeaking() async {
        await MainActor.run {
            Self.speech.stop()
        }
    }

    func openInEudic(text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "eudic://dict/\(encoded)")
        else { return false }
        return await MainActor.run {
            NSWorkspace.shared.open(url)
        }
    }
}
