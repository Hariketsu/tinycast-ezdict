import Foundation
import TinycastProtocol

// MARK: - Language & Query Classification

public enum EzdictLanguage: String, CaseIterable, Codable, Sendable {
    case auto
    case zhHans = "zh-Hans"
    case en
    case ja
    case ko
    case fr
    case de
    case es

    public var displayName: String {
        switch self {
        case .auto: "自动"
        case .zhHans: "简体中文"
        case .en: "English"
        case .ja: "日本語"
        case .ko: "한국어"
        case .fr: "Français"
        case .de: "Deutsch"
        case .es: "Español"
        }
    }

    public var shortName: String {
        switch self {
        case .auto: "Auto"
        case .zhHans: "中"
        case .en: "EN"
        case .ja: "日"
        case .ko: "韩"
        case .fr: "FR"
        case .de: "DE"
        case .es: "ES"
        }
    }

    public var bcp47: String {
        switch self {
        case .auto: "en"
        case .zhHans: "zh-CN"
        case .en: "en-US"
        case .ja: "ja-JP"
        case .ko: "ko-KR"
        case .fr: "fr-FR"
        case .de: "de-DE"
        case .es: "es-ES"
        }
    }

    public var youdaoCode: String {
        switch self {
        case .auto: "auto"
        case .zhHans: "zh-CHS"
        case .en: "en"
        case .ja: "ja"
        case .ko: "ko"
        case .fr: "fr"
        case .de: "de"
        case .es: "es"
        }
    }

    public var bingCode: String {
        switch self {
        case .auto: "auto-detect"
        case .zhHans: "zh-Hans"
        case .en: "en"
        case .ja: "ja"
        case .ko: "ko"
        case .fr: "fr"
        case .de: "de"
        case .es: "es"
        }
    }
}

public enum TranslationStyle: String, CaseIterable, Codable, Sendable {
    case natural
    case literal
    case casual

    public var displayName: String {
        switch self {
        case .natural: "自然译法"
        case .literal: "简洁直译"
        case .casual: "口语解释"
        }
    }
}

public enum ThinkingLevel: String, CaseIterable, Codable, Sendable {
    case off
    case low
    case medium
    case high

    public var displayName: String {
        switch self {
        case .off: "关闭"
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }
}

public enum QueryKind: String, Codable, Sendable, Equatable {
    case word
    case text
}

// MARK: - Provider & Configuration

public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case deepseek
    case localProxy = "local-proxy"
    case openrouter
    case ollama
    case custom

    public var displayName: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .localProxy: "本地代理"
        case .openrouter: "OpenRouter"
        case .ollama: "Ollama"
        case .custom: "自定义"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .deepseek: "https://api.deepseek.com"
        case .localProxy: "http://127.0.0.1:3425"
        case .openrouter: "https://openrouter.ai/api/v1"
        case .ollama: "http://127.0.0.1:11434/v1"
        case .custom: ""
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepseek: "deepseek-flash"
        case .localProxy: "deepseek-flash"
        case .openrouter: "google/gemini-2.5-flash"
        case .ollama: "qwen2.5:14b"
        case .custom: ""
        }
    }
}

public struct EzdictConfig: Codable, Sendable, Equatable {
    public var provider: ProviderID
    public var baseURL: String
    public var model: String
    public var thinking: ThinkingLevel
    public var primaryTarget: EzdictLanguage
    public var secondTarget: EzdictLanguage
    public var showWordDictionary: Bool
    public var streamOutput: Bool
    public var autoSpeakWord: Bool
    public var enableAppleTranslate: Bool
    public var enableYoudaoDict: Bool
    public var enableBingTranslate: Bool
    public var defaultStyle: TranslationStyle
    /// Cached per-provider API keys only when saved via Model Settings Form; host secret pref overrides active provider if present.
    public var maxTokens: Int?

    public init(
        provider: ProviderID = .deepseek,
        baseURL: String = ProviderID.deepseek.defaultBaseURL,
        model: String = ProviderID.deepseek.defaultModel,
        thinking: ThinkingLevel = .off,
        primaryTarget: EzdictLanguage = .zhHans,
        secondTarget: EzdictLanguage = .en,
        showWordDictionary: Bool = true,
        streamOutput: Bool = true,
        autoSpeakWord: Bool = false,
        enableAppleTranslate: Bool = true,
        enableYoudaoDict: Bool = true,
        enableBingTranslate: Bool = true,
        defaultStyle: TranslationStyle = .natural,
        maxTokens: Int? = nil
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.thinking = thinking
        self.primaryTarget = primaryTarget
        self.secondTarget = secondTarget
        self.showWordDictionary = showWordDictionary
        self.streamOutput = streamOutput
        self.autoSpeakWord = autoSpeakWord
        self.enableAppleTranslate = enableAppleTranslate
        self.enableYoudaoDict = enableYoudaoDict
        self.enableBingTranslate = enableBingTranslate
        self.defaultStyle = defaultStyle
        self.maxTokens = maxTokens
    }
}

// MARK: - Word Dictionary Entry & Translation Results

public struct WordSense: Codable, Sendable, Equatable {
    public var partOfSpeech: String
    public var definition: String
    public var example: String?
    public var exampleTranslation: String?

    public init(
        partOfSpeech: String,
        definition: String,
        example: String? = nil,
        exampleTranslation: String? = nil
    ) {
        self.partOfSpeech = partOfSpeech
        self.definition = definition
        self.example = example
        self.exampleTranslation = exampleTranslation
    }
}

public struct WordForm: Codable, Sendable, Equatable {
    public var label: String
    public var word: String

    public init(label: String, word: String) {
        self.label = label
        self.word = word
    }
}

public struct WordEntry: Codable, Sendable, Equatable {
    public var headword: String
    public var translation: String
    public var phonetic: String?
    public var summary: String?
    public var senses: [WordSense]
    public var forms: [WordForm]
    public var note: String?

    public init(
        headword: String,
        translation: String,
        phonetic: String? = nil,
        summary: String? = nil,
        senses: [WordSense] = [],
        forms: [WordForm] = [],
        note: String? = nil
    ) {
        self.headword = headword
        self.translation = translation
        self.phonetic = phonetic
        self.summary = summary
        self.senses = senses
        self.forms = forms
        self.note = note
    }
}

public enum EngineSource: String, Codable, Sendable, Equatable {
    case llm
    case youdao
    case apple
    case bing
    case ocr

    public var displayName: String {
        switch self {
        case .llm: "AI"
        case .youdao: "有道词典"
        case .apple: "Apple 翻译"
        case .bing: "Bing 翻译"
        case .ocr: "截图"
        }
    }
}

public struct TranslationResult: Codable, Sendable, Equatable {
    public var engine: EngineSource
    public var engineLabel: String
    public var from: EzdictLanguage
    public var to: EzdictLanguage
    public var text: String
    public var wordEntry: WordEntry?
    public var note: String?
    public var elapsedMs: Int?
    public var isStreaming: Bool
    public var errorMessage: String?

    public init(
        engine: EngineSource,
        engineLabel: String? = nil,
        from: EzdictLanguage,
        to: EzdictLanguage,
        text: String,
        wordEntry: WordEntry? = nil,
        note: String? = nil,
        elapsedMs: Int? = nil,
        isStreaming: Bool = false,
        errorMessage: String? = nil
    ) {
        self.engine = engine
        self.engineLabel = engineLabel ?? engine.displayName
        self.from = from
        self.to = to
        self.text = text
        self.wordEntry = wordEntry
        self.note = note
        self.elapsedMs = elapsedMs
        self.isStreaming = isStreaming
        self.errorMessage = errorMessage
    }
}

// MARK: - History & Favorites

public struct HistoryItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var source: String
    public var result: String
    public var from: EzdictLanguage
    public var to: EzdictLanguage
    public var kind: QueryKind
    public var origin: String // "text" | "ocr" | "selection"
    public var isFavorite: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        source: String,
        result: String,
        from: EzdictLanguage,
        to: EzdictLanguage,
        kind: QueryKind,
        origin: String = "text",
        isFavorite: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.result = result
        self.from = from
        self.to = to
        self.kind = kind
        self.origin = origin
        self.isFavorite = isFavorite
        self.createdAt = createdAt
    }
}

public enum HistoryFilter: String, CaseIterable, Sendable {
    case all
    case favorites
    case ocr

    public var displayName: String {
        switch self {
        case .all: "全部"
        case .favorites: "收藏"
        case .ocr: "截图"
        }
    }
}

// MARK: - Screen State Snapshot for UI Builders

public struct EzdictScreenState: Sendable {
    public var query: String
    public var fromLanguage: EzdictLanguage
    public var targetLanguage: EzdictLanguage
    public var style: TranslationStyle
    public var queryKind: QueryKind
    public var results: [TranslationResult]
    public var selectedResultID: String?
    public var history: [HistoryItem]
    public var historyFilter: HistoryFilter
    public var hasClipboardImage: Bool
    public var isLoading: Bool
    public var activeModelLabel: String
    public var statusMessage: String?

    public init(
        query: String = "",
        fromLanguage: EzdictLanguage = .auto,
        targetLanguage: EzdictLanguage = .zhHans,
        style: TranslationStyle = .natural,
        queryKind: QueryKind = .text,
        results: [TranslationResult] = [],
        selectedResultID: String? = nil,
        history: [HistoryItem] = [],
        historyFilter: HistoryFilter = .all,
        hasClipboardImage: Bool = false,
        isLoading: Bool = false,
        activeModelLabel: String = "deepseek-flash",
        statusMessage: String? = nil
    ) {
        self.query = query
        self.fromLanguage = fromLanguage
        self.targetLanguage = targetLanguage
        self.style = style
        self.queryKind = queryKind
        self.results = results
        self.selectedResultID = selectedResultID
        self.history = history
        self.historyFilter = historyFilter
        self.hasClipboardImage = hasClipboardImage
        self.isLoading = isLoading
        self.activeModelLabel = activeModelLabel
        self.statusMessage = statusMessage
    }
}

// MARK: - Shared Action IDs & Command IDs

public enum EzdictCommandID {
    public static let translate = "translate"
    public static let translateSelection = "translate-selection"
    public static let modelSettings = "model-settings"
}

public enum EzdictActionID {
    public static let copyTranslation = "copy-translation"
    public static let pasteTranslation = "paste-translation"
    public static let speak = "speak"
    public static let copySource = "copy-source"
    public static let toggleFavorite = "toggle-favorite"
    public static let compareEngines = "compare-engines"
    public static let retranslate = "retranslate"
    public static let cycleStyle = "cycle-style"
    public static let cycleLanguage = "cycle-language"
    public static let captureOCR = "capture-ocr"
    public static let recognizeClipboard = "recognize-clipboard"
    public static let openInEudic = "open-eudic"
    public static let openModelSettings = "open-model-settings"
    public static let deleteHistory = "delete-history"
    public static let translateClipboardImage = "translate-clipboard-image"
    public static let backToHistory = "back-to-history"
    public static let testConnection = "test-connection"
}
