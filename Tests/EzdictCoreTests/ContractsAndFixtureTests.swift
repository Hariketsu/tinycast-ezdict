import EzdictCore
import Foundation
import Testing
import TinycastProtocol

private let repoRootURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // EzdictCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // repo root

private func loadValidatedManifest() throws -> ExtensionManifest {
    let url = repoRootURL.appendingPathComponent("extension/extension.json")
    return try ExtensionManifest.validated(from: Data(contentsOf: url))
}

@Suite("Contracts and Fixtures")
struct ContractsAndFixtureTests {
    @Test("WordEntry Codable and Sendable round-trip")
    func wordEntryRoundTrip() async throws {
        let entry = WordEntry(
            headword: "ephemeral",
            translation: "短暂的；瞬息的",
            phonetic: "/ɪˈfemərəl/",
            summary: "lasts for a very short time",
            senses: [
                WordSense(
                    partOfSpeech: "adj.",
                    definition: "短暂的；转瞬即逝的",
                    example: "Fame in the internet age is often ephemeral.",
                    exampleTranslation: "互联网时代的名声往往是转瞬即逝的。"
                )
            ],
            forms: [
                WordForm(label: "adv.", word: "ephemerally"),
                WordForm(label: "n.", word: "ephemerality"),
            ],
            note: "常见于书面语"
        )

        let decoded = try await Task.detached { () -> WordEntry in
            let data = try JSONEncoder().encode(entry)
            return try JSONDecoder().decode(WordEntry.self, from: data)
        }.value

        #expect(decoded == entry)
    }

    @Test("TranslationResult Codable, Sendable, and default engineLabel")
    func translationResultRoundTrip() async throws {
        let defaultLabelResult = TranslationResult(
            engine: .youdao,
            from: .en,
            to: .zhHans,
            text: "短暂的"
        )
        #expect(defaultLabelResult.engineLabel == EngineSource.youdao.displayName)
        #expect(!defaultLabelResult.isStreaming)
        #expect(defaultLabelResult.errorMessage == nil)

        let fullResult = TranslationResult(
            engine: .llm,
            engineLabel: "DeepSeek",
            from: .en,
            to: .zhHans,
            text: "短暂的",
            wordEntry: WordEntry(headword: "ephemeral", translation: "短暂的"),
            note: "natural",
            elapsedMs: 312,
            isStreaming: true,
            errorMessage: nil
        )

        let decoded = try await Task.detached { () -> TranslationResult in
            let data = try JSONEncoder().encode(fullResult)
            return try JSONDecoder().decode(TranslationResult.self, from: data)
        }.value

        #expect(decoded == fullResult)
    }

    @Test("HistoryItem Codable and Sendable round-trip")
    func historyItemRoundTrip() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_766_100_000)
        let item = HistoryItem(
            id: "hist-001",
            source: "ubiquitous",
            result: "无处不在的",
            from: .en,
            to: .zhHans,
            kind: .word,
            origin: "ocr",
            isFavorite: true,
            createdAt: fixedDate
        )

        let decoded = try await Task.detached { () -> HistoryItem in
            let data = try JSONEncoder().encode(item)
            return try JSONDecoder().decode(HistoryItem.self, from: data)
        }.value

        #expect(decoded == item)
        #expect(decoded.id == "hist-001")
    }

    @Test("EzdictScreenState defaults and Sendable transfer")
    func screenStateDefaultsAndSendable() async throws {
        let empty = EzdictScreenState()
        #expect(empty.query == "")
        #expect(empty.fromLanguage == .auto)
        #expect(empty.targetLanguage == .zhHans)
        #expect(empty.style == .natural)
        #expect(empty.queryKind == .text)
        #expect(empty.results.isEmpty)
        #expect(empty.selectedResultID == nil)
        #expect(empty.history.isEmpty)
        #expect(empty.historyFilter == .all)
        #expect(!empty.hasClipboardImage)
        #expect(!empty.isLoading)
        #expect(empty.activeModelLabel == "deepseek-flash")
        #expect(empty.statusMessage == nil)

        let populated = EzdictScreenState(
            query: "hello",
            fromLanguage: .en,
            targetLanguage: .zhHans,
            style: .literal,
            queryKind: .word,
            results: [TranslationResult(engine: .apple, from: .en, to: .zhHans, text: "你好")],
            selectedResultID: "apple",
            history: [
                HistoryItem(
                    id: "h1",
                    source: "hello",
                    result: "你好",
                    from: .en,
                    to: .zhHans,
                    kind: .word,
                    createdAt: Date(timeIntervalSince1970: 1_766_100_000)
                )
            ],
            historyFilter: .favorites,
            hasClipboardImage: true,
            isLoading: true,
            activeModelLabel: "qwen2.5:14b",
            statusMessage: "正在翻译"
        )

        let transferred = await Task.detached { populated }.value
        #expect(transferred.query == "hello")
        #expect(transferred.fromLanguage == .en)
        #expect(transferred.targetLanguage == .zhHans)
        #expect(transferred.style == .literal)
        #expect(transferred.queryKind == .word)
        #expect(transferred.results == populated.results)
        #expect(transferred.selectedResultID == "apple")
        #expect(transferred.history == populated.history)
        #expect(transferred.historyFilter == .favorites)
        #expect(transferred.hasClipboardImage)
        #expect(transferred.isLoading)
        #expect(transferred.activeModelLabel == "qwen2.5:14b")
        #expect(transferred.statusMessage == "正在翻译")
    }

    @Test("Manifest permissions match required set exactly")
    func manifestPermissionsExactSet() throws {
        let manifest = try loadValidatedManifest()
        let expected: Set<ExtensionPermission> = [
            .network,
            .accessibility,
            .clipboardRead,
            .paste,
            .screenCapture,
            .openApplications,
        ]
        #expect(Set(manifest.permissions) == expected)
        #expect(manifest.permissions.count == expected.count)
    }

    @Test("Manifest commands match EzdictCommandID and modes")
    func manifestCommandsMatchContract() throws {
        let manifest = try loadValidatedManifest()
        let commandsByName = Dictionary(uniqueKeysWithValues: manifest.commands.map { ($0.name, $0) })

        #expect(commandsByName.count == 3)
        #expect(
            Set(commandsByName.keys) == [
                EzdictCommandID.translate,
                EzdictCommandID.translateSelection,
                EzdictCommandID.modelSettings,
            ]
        )

        let translate = try #require(commandsByName[EzdictCommandID.translate])
        #expect(translate.mode == .view)
        let translateArgs = try #require(translate.arguments)
        #expect(translateArgs.count == 1)
        #expect(translateArgs[0].name == "query")
        #expect(translateArgs[0].kind == .text)
        #expect(!translateArgs[0].isRequired)

        let selection = try #require(commandsByName[EzdictCommandID.translateSelection])
        #expect(selection.mode == .noView)

        let settings = try #require(commandsByName[EzdictCommandID.modelSettings])
        #expect(settings.mode == .view)
    }

    @Test("EzdictActionID values are unique and non-empty")
    func actionIDsAreUnique() {
        let allActionIDs = [
            EzdictActionID.copyTranslation,
            EzdictActionID.pasteTranslation,
            EzdictActionID.speak,
            EzdictActionID.copySource,
            EzdictActionID.toggleFavorite,
            EzdictActionID.compareEngines,
            EzdictActionID.retranslate,
            EzdictActionID.cycleStyle,
            EzdictActionID.cycleLanguage,
            EzdictActionID.captureOCR,
            EzdictActionID.recognizeClipboard,
            EzdictActionID.openInEudic,
            EzdictActionID.openModelSettings,
            EzdictActionID.deleteHistory,
            EzdictActionID.translateClipboardImage,
            EzdictActionID.backToHistory,
            EzdictActionID.testConnection,
        ]

        #expect(allActionIDs.allSatisfy { !$0.isEmpty })
        #expect(Set(allActionIDs).count == allActionIDs.count)
    }

    @Test("extension/assets/icon.png exists and starts with valid PNG magic bytes")
    func iconAssetIsValidPNG() throws {
        let iconURL = repoRootURL.appendingPathComponent("extension/assets/icon.png")
        let data = try Data(contentsOf: iconURL)
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        #expect(data.count > pngSignature.count)
        #expect(Array(data.prefix(pngSignature.count)) == pngSignature)
    }
}
