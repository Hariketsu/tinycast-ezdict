import EzdictCore
import Foundation
import Testing
import TinycastProtocol

@Suite("Core Services and UI")
struct CoreAndUITests {
    @Test("isWordQuery distinguishes short words from sentences")
    func wordClassification() {
        #expect(LanguageDetector.isWordQuery("resilient"))
        #expect(LanguageDetector.isWordQuery("look up"))
        #expect(LanguageDetector.isWordQuery("self-contained"))
        #expect(LanguageDetector.isWordQuery("苹果"))
        #expect(LanguageDetector.isWordQuery("优雅降级"))
        #expect(!LanguageDetector.isWordQuery(""))
        #expect(!LanguageDetector.isWordQuery("This is a complete sentence."))
        #expect(!LanguageDetector.isWordQuery("one two three four"))
        #expect(!LanguageDetector.isWordQuery("hello\nworld"))
    }

    @Test("LanguageDetector recognizes scripts and resolves target flipping")
    func detectionAndRouting() {
        #expect(LanguageDetector.detect("苹果") == .zhHans)
        #expect(LanguageDetector.detect("こんにちは") == .ja)
        #expect(LanguageDetector.detect("안녕하세요") == .ko)
        #expect(LanguageDetector.detect("The sandbox only covers shell commands.") == .en)
        #expect(LanguageDetector.resolveTarget(for: .zhHans, primary: .zhHans, second: .en) == .en)
        #expect(LanguageDetector.resolveTarget(for: .en, primary: .zhHans, second: .en) == .zhHans)
    }

    @Test("OpenAICompatibleClient parses SSE lines and normalizes URLs")
    func sseAndURLNormalization() {
        #expect(OpenAICompatibleClient.normalizeBaseURL("https://api.deepseek.com/") == "https://api.deepseek.com")
        #expect(
            OpenAICompatibleClient.endpointURL(baseURL: "https://api.deepseek.com/", path: "chat/completions")?.absoluteString
                == "https://api.deepseek.com/v1/chat/completions"
        )
        #expect(
            OpenAICompatibleClient.endpointURL(baseURL: "http://127.0.0.1:3425/v1/", path: "models")?.absoluteString
                == "http://127.0.0.1:3425/v1/models"
        )
        #expect(OpenAICompatibleClient.parseSSELine("data: [DONE]") == .done)
        #expect(OpenAICompatibleClient.parseSSELine(": keep-alive") == .ignore)
        #expect(
            OpenAICompatibleClient.parseSSELine(#"data: {"choices":[{"delta":{"content":"你好"}}]}"#)
                == .delta("你好")
        )
        #expect(
            OpenAICompatibleClient.parseSSELine(#"data: {"choices":[{"delta":{"reasoning_content":"think"}}]}"#)
                == .reasoning("think")
        )
    }

    @Test("WordEntryStreamParser recovers partial and fenced JSON gracefully")
    func partialWordParser() {
        let partial = """
        ```json
        {"headword":"resilient","translation":"有弹性的","phonetic":"/rɪˈzɪl.jənt/","senses":[{"partOfSpeech":"adj.","definition":"能迅速恢复的","example":"A resilient team."}]
        """
        let entry = WordEntryStreamParser.parse(partial)
        #expect(entry != nil)
        #expect(entry?.headword == "resilient")
        #expect(entry?.translation == "有弹性的")
        #expect(entry?.phonetic == "/rɪˈzɪl.jənt/")
        #expect(entry?.senses.count == 1)
    }

    @Test("HistoryStore deduplicates, preserves favorites, and filters cleanly")
    func historyStoreLifecycle() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezdict-history-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = HistoryStore(dataFolder: dir)
        let first = HistoryItem(
            id: "a",
            source: "ephemeral",
            result: "短暂的",
            from: .en,
            to: .zhHans,
            kind: .word,
            origin: "text",
            isFavorite: true
        )
        _ = await store.record(first)
        _ = await store.record(
            HistoryItem(
                id: "b",
                source: "ephemeral",
                result: "短暂的；转瞬即逝的",
                from: .en,
                to: .zhHans,
                kind: .word,
                origin: "text",
                isFavorite: false
            )
        )
        let all = await store.load()
        #expect(all.count == 1)
        #expect(all.first?.result == "短暂的；转瞬即逝的")
        #expect(all.first?.isFavorite == true)

        _ = await store.record(
            HistoryItem(
                id: "ocr-1",
                source: "Graceful degradation",
                result: "优雅降级",
                from: .en,
                to: .zhHans,
                kind: .text,
                origin: "ocr"
            )
        )
        #expect(await store.filter(.favorites).count == 1)
        #expect(await store.filter(.ocr).count == 1)
    }

    @Test("ShortcutPolicy enforces Tinycast reserved keys and modifiers")
    func shortcutValidation() {
        #expect(ShortcutPolicy.isLegal(.init(key: "r", modifiers: [.command])))
        #expect(ShortcutPolicy.isLegal(.init(key: "p", modifiers: [.command, .shift])))
        #expect(!ShortcutPolicy.isLegal(.init(key: "k", modifiers: [.command])))
        #expect(!ShortcutPolicy.isLegal(.init(key: "p", modifiers: [.command])))
        #expect(!ShortcutPolicy.isLegal(.init(key: "c", modifiers: [.command])))
        #expect(!ShortcutPolicy.isLegal(.init(key: "a", modifiers: [.option])))
        #expect(!ShortcutPolicy.isLegal(.init(key: "n", modifiers: [.control])))
    }

    @Test("ScreenBuilders omits pinned OCR promo rows and keeps jargon out of UI")
    func uiQualityGuards() {
        let historyEmptyClip = ScreenBuilders.historyList(
            state: EzdictScreenState(hasClipboardImage: false)
        )
        #expect(historyEmptyClip.searchPlaceholder == "搜索历史")
        let emptyTitles = historyEmptyClip.sections.flatMap(\.items).map(\.title)
        #expect(!emptyTitles.contains("翻译剪贴板图片"))
        #expect(!emptyTitles.contains("框选屏幕翻译"))

        let historyWithClip = ScreenBuilders.historyList(
            state: EzdictScreenState(hasClipboardImage: true)
        )
        let clipTitles = historyWithClip.sections.flatMap(\.items).map(\.title)
        #expect(clipTitles.contains("翻译剪贴板图片"))

        let wordList = ScreenBuilders.wordLookupList(state: EzdictScreenState(query: "resilient", queryKind: .word))
        #expect(wordList.searchPlaceholder == "输入文字")
        #expect(wordList.showsPreview == true)

        let forbidden = ["Keychain", "Host API", "GFM", "SQLite", "revision"]
        let detail = ScreenBuilders.translationDetail(
            state: EzdictScreenState(
                query: "hello",
                results: [TranslationResult(engine: .llm, from: .en, to: .zhHans, text: "你好")]
            )
        )
        let allText = (detail.markdown + (detail.actions.map(\.title).joined(separator: " ")))
        for term in forbidden {
            #expect(!allText.contains(term), "Unexpected engineering jargon in UI: \(term)")
        }
    }
}
