import Foundation
import TinycastProtocol

/// Approved reading-first, calm Tinycast UI builders for Ezdict.
public enum ScreenBuilders {
    public static let clipboardImageItemID = "contextual-clipboard-image"

    private static let targetLanguageOptions: [EzdictLanguage] =
        EzdictLanguage.allCases.filter { $0 != .auto }

    // MARK: - Primary Screens

    /// Clean, calm Markdown translation prose view (no source chat bubble in the body).
    /// Note: TinycastProtocol v1.0.0 `ExtensionUI.Detail` does not yet expose `handlesSearch`
    /// or `searchPlaceholder`; the header search hook will wire in once the host patch lands.
    public static func translationDetail(state: EzdictScreenState) -> ExtensionUI.Detail {
        let selected = selectedResult(in: state)
        let markdown: String
        if let selected {
            markdown = formatResultMarkdown(selected, modelLabel: state.activeModelLabel)
        } else if state.isLoading {
            markdown = ""
        } else if let status = state.statusMessage, !status.isEmpty {
            markdown = status
        } else {
            markdown = "输入文字开始翻译"
        }

        let isFavorited = isCurrentQueryFavorited(in: state)
        return ExtensionUI.Detail(
            markdown: markdown,
            isLoading: state.isLoading,
            actions: translationActions(isFavorited: isFavorited, includeCompare: true),
            metadata: nil
        )
    }

    /// 50/50 split List + Preview for word lookup (AI first, 有道词典, Apple 翻译 / Bing 翻译).
    public static func wordLookupList(state: EzdictScreenState) -> ExtensionUI.List {
        let ordered = orderedWordResults(state.results)
        let grouped = groupWordResults(ordered)
        let sections = grouped.map { group in
            ExtensionUI.List.Section(
                title: group.title,
                items: group.items.map { entry in
                    wordItem(
                        for: entry.result,
                        id: entry.id,
                        state: state
                    )
                }
            )
        }

        let firstID = sections.first?.items.first?.id
        let selectedID = state.selectedResultID ?? firstID
        let emptyState: ExtensionUI.EmptyState?
        if sections.isEmpty && !state.isLoading {
            emptyState = ExtensionUI.EmptyState(
                kind: .noData,
                title: state.statusMessage ?? "暂无结果",
                message: "换个词或切换目标语言试试"
            )
        } else {
            emptyState = nil
        }

        return ExtensionUI.List(
            sections: sections,
            isLoading: state.isLoading,
            handlesSearch: true,
            searchPlaceholder: "输入文字",
            filter: targetLanguageFilter(),
            emptyState: emptyState,
            showsPreview: true,
            controls: ExtensionUI.CollectionControls(
                searchText: state.query.isEmpty ? nil : state.query,
                selectedItemID: selectedID,
                initialFilterID: state.targetLanguage.rawValue
            )
        )
    }

    /// Calm history list with NO pinned promotional rows.
    /// Shows ONE quiet contextual clipboard-image row only when `state.hasClipboardImage` is true.
    public static func historyList(state: EzdictScreenState) -> ExtensionUI.List {
        var sections: [ExtensionUI.List.Section] = []

        if state.hasClipboardImage {
            let clipboardItem = ExtensionUI.List.Item(
                id: clipboardImageItemID,
                title: "翻译剪贴板图片",
                subtitle: "刚才截取",
                image: .symbol("photo", tint: .secondary),
                actions: clipboardContextualActions()
            )
            sections.append(ExtensionUI.List.Section(items: [clipboardItem]))
        }

        let filtered = filteredHistory(state.history, filter: state.historyFilter, query: state.query)
        if !filtered.isEmpty {
            let items = filtered.map { historyItem($0) }
            sections.append(ExtensionUI.List.Section(title: historySectionTitle(state.historyFilter), items: items))
        }

        let emptyState: ExtensionUI.EmptyState?
        if filtered.isEmpty && !state.hasClipboardImage && !state.isLoading {
            let title: String
            switch state.historyFilter {
            case .all: title = "暂无历史记录"
            case .favorites: title = "暂无收藏"
            case .ocr: title = "暂无截图记录"
            }
            emptyState = ExtensionUI.EmptyState(
                kind: state.query.isEmpty ? .noData : .noMatches,
                title: title,
                message: state.query.isEmpty ? "输入文字即可开始翻译" : "按下回车直接翻译这段文字"
            )
        } else {
            emptyState = nil
        }

        let firstID = sections.first?.items.first?.id
        return ExtensionUI.List(
            sections: sections,
            isLoading: state.isLoading,
            handlesSearch: true,
            searchPlaceholder: "搜索历史",
            filter: historyFilter(),
            emptyState: emptyState,
            showsPreview: true,
            controls: ExtensionUI.CollectionControls(
                searchText: state.query.isEmpty ? nil : state.query,
                selectedItemID: state.selectedResultID ?? firstID,
                initialFilterID: state.historyFilter.rawValue
            )
        )
    }

    /// Native settings form for provider, model, thinking level, and reading options.
    public static func modelSettingsForm(
        config: EzdictConfig,
        apiKeyPresent: Bool,
        availableModels: [String] = [],
        statusMessage: String? = nil,
        isTesting: Bool = false
    ) -> ExtensionUI.Form {
        let providerOptions = ProviderID.allCases.map {
            ExtensionUI.Form.Option(value: $0.rawValue, title: $0.displayName)
        }
        let thinkingOptions = ThinkingLevel.allCases.map {
            ExtensionUI.Form.Option(value: $0.rawValue, title: $0.displayName)
        }

        let modelField: ExtensionUI.Form.Field
        if !availableModels.isEmpty {
            var values = availableModels
            if !config.model.isEmpty && !values.contains(config.model) {
                values.insert(config.model, at: 0)
            }
            let options = values.map { ExtensionUI.Form.Option(value: $0, title: $0) }
            modelField = ExtensionUI.Form.Field(
                id: "model",
                title: "模型",
                kind: .dropdown(options: options, value: config.model.isEmpty ? values.first : config.model)
            )
        } else {
            let placeholder = config.provider.defaultModel.isEmpty ? "输入模型名称" : config.provider.defaultModel
            modelField = ExtensionUI.Form.Field(
                id: "model",
                title: "模型",
                kind: .text(value: config.model, placeholder: placeholder)
            )
        }

        let baseURLPlaceholder = config.provider.defaultBaseURL.isEmpty
            ? "https://api.example.com/v1"
            : config.provider.defaultBaseURL
        let apiKeyPlaceholder = apiKeyPresent ? "已保存，留空保持不变" : "输入密钥"

        var fields: [ExtensionUI.Form.Field] = [
            ExtensionUI.Form.Field(
                id: "provider",
                title: "服务商",
                kind: .dropdown(options: providerOptions, value: config.provider.rawValue),
                events: [.change]
            ),
            ExtensionUI.Form.Field(
                id: "thinking",
                title: "思考深度",
                kind: .dropdown(options: thinkingOptions, value: config.thinking.rawValue)
            ),
            ExtensionUI.Form.Field(
                id: "baseURL",
                title: "接口地址",
                kind: .text(value: config.baseURL, placeholder: baseURLPlaceholder)
            ),
            modelField,
            ExtensionUI.Form.Field(
                id: "apiKey",
                title: "密钥",
                kind: .secureText(placeholder: apiKeyPlaceholder)
            ),
            ExtensionUI.Form.Field(
                id: "separator-display",
                title: "阅读选项",
                kind: .separator
            ),
            ExtensionUI.Form.Field(
                id: "showWordDictionary",
                title: "单词显示词典",
                kind: .checkbox(config.showWordDictionary)
            ),
            ExtensionUI.Form.Field(
                id: "streamOutput",
                title: "流式输出",
                kind: .checkbox(config.streamOutput)
            ),
            ExtensionUI.Form.Field(
                id: "autoSpeakWord",
                title: "自动朗读单词",
                kind: .checkbox(config.autoSpeakWord)
            ),
        ]

        if isTesting {
            fields.append(
                ExtensionUI.Form.Field(
                    id: "status-testing",
                    title: "正在测试连接…",
                    kind: .separator
                )
            )
        } else if let statusMessage, !statusMessage.isEmpty {
            fields.append(
                ExtensionUI.Form.Field(
                    id: "status-message",
                    title: statusMessage,
                    kind: .separator
                )
            )
        }

        let actions: [ExtensionUI.Action] = [
            ExtensionUI.Action(id: "save", title: "保存", image: .symbol("checkmark")),
            ExtensionUI.Action(
                id: EzdictActionID.testConnection,
                title: isTesting ? "正在测试…" : "测试连接",
                image: .symbol("bolt"),
                shortcut: shortcut("t", [.command]),
                isEnabled: !isTesting
            ),
        ]

        return ExtensionUI.Form(fields: fields, actions: actions)
    }

    // MARK: - Preview Builders

    public static func previewDetail(
        for result: TranslationResult,
        modelLabel: String,
        isFavorited: Bool = false
    ) -> ExtensionUI.Detail {
        ExtensionUI.Detail(
            markdown: formatResultMarkdown(result, modelLabel: modelLabel),
            isLoading: result.isStreaming,
            actions: translationActions(isFavorited: isFavorited, includeCompare: false)
        )
    }

    public static func previewDetail(for item: HistoryItem) -> ExtensionUI.Detail {
        var paragraphs: [String] = []
        paragraphs.append(item.result)
        let route = languagePairLabel(from: item.from, to: item.to)
        let originLabel = originDisplayName(item.origin)
        let meta = [originLabel, route].compactMap { $0 }.joined(separator: " · ")
        if !meta.isEmpty {
            paragraphs.append("*\(meta)*")
        }

        return ExtensionUI.Detail(
            markdown: paragraphs.joined(separator: "\n\n"),
            actions: historyActions(isFavorited: item.isFavorite)
        )
    }

    public static func clipboardImagePreviewDetail() -> ExtensionUI.Detail {
        ExtensionUI.Detail(
            markdown: "识别剪贴板中的图片文字并翻译。",
            actions: clipboardContextualActions()
        )
    }

    // MARK: - Deterministic Item IDs

    public static func resultItemIDs(for results: [TranslationResult]) -> [(id: String, result: TranslationResult)] {
        var seen: [EngineSource: Int] = [:]
        return results.map { result in
            let count = seen[result.engine, default: 0]
            seen[result.engine] = count + 1
            let id = count == 0 ? result.engine.rawValue : "\(result.engine.rawValue)-\(count)"
            return (id: id, result: result)
        }
    }

    public static func selectedResult(in state: EzdictScreenState) -> TranslationResult? {
        guard !state.results.isEmpty else { return nil }
        if let selectedID = state.selectedResultID {
            let pairs = resultItemIDs(for: state.results)
            if let match = pairs.first(where: { $0.id == selectedID }) {
                return match.result
            }
        }
        return state.results.first
    }

    // MARK: - Markdown Formatting

    public static func formatResultMarkdown(_ result: TranslationResult, modelLabel: String) -> String {
        var blocks: [String] = []

        if let entry = result.wordEntry {
            blocks.append(formatWordEntryMarkdown(entry, fallbackNote: result.note))
        } else if let error = result.errorMessage, result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks.append(error)
        } else {
            let cleaned = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                blocks.append(cleaned)
            }
            if let note = result.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                blocks.append("*\(note)*")
            }
        }

        let footer = compactFooter(result: result, modelLabel: modelLabel)
        if !footer.isEmpty {
            blocks.append("*\(footer)*")
        }

        return blocks.joined(separator: "\n\n")
    }

    private static func formatWordEntryMarkdown(_ entry: WordEntry, fallbackNote: String?) -> String {
        var blocks: [String] = []

        var heading = "# \(entry.headword)"
        if let phonetic = entry.phonetic?.trimmingCharacters(in: .whitespacesAndNewlines), !phonetic.isEmpty {
            heading += "\n\n*\(phonetic)*"
        }
        blocks.append(heading)

        let summary = (entry.summary ?? entry.translation).trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty {
            blocks.append(summary)
        }

        if !entry.senses.isEmpty {
            var senseLines: [String] = []
            for sense in entry.senses {
                let pos = sense.partOfSpeech.trimmingCharacters(in: .whitespacesAndNewlines)
                let def = sense.definition.trimmingCharacters(in: .whitespacesAndNewlines)
                if pos.isEmpty {
                    senseLines.append("- \(def)")
                } else {
                    senseLines.append("- **\(pos)** \(def)")
                }
                if let example = sense.example?.trimmingCharacters(in: .whitespacesAndNewlines), !example.isEmpty {
                    senseLines.append("  \(example)")
                    if let exTrans = sense.exampleTranslation?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !exTrans.isEmpty {
                        senseLines.append("  *\(exTrans)*")
                    }
                }
            }
            blocks.append(senseLines.joined(separator: "\n"))
        }

        if !entry.forms.isEmpty {
            var table: [String] = [
                "| 词形 | 变化 |",
                "| --- | --- |"
            ]
            for form in entry.forms {
                table.append("| \(escapeTableCell(form.label)) | \(escapeTableCell(form.word)) |")
            }
            blocks.append(table.joined(separator: "\n"))
        }

        let note = (entry.note ?? fallbackNote)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let note, !note.isEmpty {
            blocks.append("*\(note)*")
        }

        return blocks.joined(separator: "\n\n")
    }

    private static func compactFooter(result: TranslationResult, modelLabel: String) -> String {
        var parts: [String] = []
        let label = result.engine == .llm
            ? (modelLabel.isEmpty ? result.engineLabel : modelLabel)
            : result.engineLabel
        if !label.isEmpty {
            parts.append(label)
        }
        if let pair = languagePairLabel(from: result.from, to: result.to) {
            parts.append(pair)
        }
        if let elapsedMs = result.elapsedMs {
            parts.append(formatElapsed(elapsedMs))
        }
        return parts.joined(separator: " · ")
    }

    private static func languagePairLabel(from: EzdictLanguage, to: EzdictLanguage) -> String? {
        if from == .auto && to == .auto { return nil }
        if from == .auto { return to.shortName }
        return "\(from.shortName) → \(to.shortName)"
    }

    private static func formatElapsed(_ ms: Int) -> String {
        if ms < 1000 {
            return "\(max(0, ms))ms"
        }
        let seconds = Double(ms) / 1000.0
        return String(format: "%.1fs", seconds)
    }

    private static func escapeTableCell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: - Word Lookup Helpers

    private static func orderedWordResults(_ results: [TranslationResult]) -> [(id: String, result: TranslationResult)] {
        let priority: [EngineSource: Int] = [
            .llm: 0,
            .youdao: 1,
            .apple: 2,
            .bing: 3,
            .ocr: 4,
        ]
        return resultItemIDs(for: results).sorted { lhs, rhs in
            priority[lhs.result.engine, default: 99] < priority[rhs.result.engine, default: 99]
        }
    }

    private static func groupWordResults(
        _ ordered: [(id: String, result: TranslationResult)]
    ) -> [(title: String, items: [(id: String, result: TranslationResult)])] {
        var groups: [(title: String, items: [(id: String, result: TranslationResult)])] = []
        for entry in ordered {
            let title = sectionTitle(for: entry.result.engine)
            if let idx = groups.firstIndex(where: { $0.title == title }) {
                groups[idx].items.append(entry)
            } else {
                groups.append((title: title, items: [entry]))
            }
        }
        return groups
    }

    private static func sectionTitle(for engine: EngineSource) -> String {
        switch engine {
        case .llm: "AI"
        case .youdao: "有道词典"
        case .apple: "Apple 翻译"
        case .bing: "Bing 翻译"
        case .ocr: "截图"
        }
    }

    private static func dotColor(for engine: EngineSource) -> ExtensionUI.Color {
        switch engine {
        case .llm: .purple
        case .youdao: .blue
        case .apple: .green
        case .bing: .gray
        case .ocr: .red
        }
    }

    private static func wordItem(
        for result: TranslationResult,
        id: String,
        state: EzdictScreenState
    ) -> ExtensionUI.List.Item {
        let title = compactResultTitle(result)
        let subtitle: String?
        if let phonetic = result.wordEntry?.phonetic?.trimmingCharacters(in: .whitespacesAndNewlines),
           !phonetic.isEmpty {
            subtitle = phonetic
        } else if result.engine == .llm, !state.activeModelLabel.isEmpty {
            subtitle = state.activeModelLabel
        } else {
            subtitle = nil
        }

        var accessories: [ExtensionUI.List.Accessory] = []
        if result.isStreaming {
            accessories.append(.text("生成中"))
        } else if let ms = result.elapsedMs {
            accessories.append(.text(formatElapsed(ms)))
        }

        return ExtensionUI.List.Item(
            id: id,
            title: title,
            subtitle: subtitle,
            image: .symbol("circle.fill", tint: dotColor(for: result.engine)),
            accessories: accessories.isEmpty ? nil : accessories,
            actions: translationActions(
                isFavorited: isCurrentQueryFavorited(in: state),
                includeCompare: false
            )
        )
    }

    private static func compactResultTitle(_ result: TranslationResult) -> String {
        if let entry = result.wordEntry {
            let trimmed = entry.translation.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return singleLine(trimmed)
            }
            return entry.headword
        }
        let trimmed = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return singleLine(trimmed)
        }
        if let error = result.errorMessage, !error.isEmpty {
            return singleLine(error)
        }
        return result.isStreaming ? "正在翻译…" : "暂无译文"
    }

    private static func singleLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - History Helpers

    private static func filteredHistory(
        _ items: [HistoryItem],
        filter: HistoryFilter,
        query: String
    ) -> [HistoryItem] {
        let byFilter: [HistoryItem]
        switch filter {
        case .all:
            byFilter = items
        case .favorites:
            byFilter = items.filter(\.isFavorite)
        case .ocr:
            byFilter = items.filter { $0.origin == "ocr" }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return byFilter }
        return byFilter.filter {
            $0.source.localizedCaseInsensitiveContains(trimmed)
                || $0.result.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private static func historySectionTitle(_ filter: HistoryFilter) -> String {
        switch filter {
        case .all: "最近"
        case .favorites: "收藏"
        case .ocr: "截图"
        }
    }

    private static func historyItem(_ item: HistoryItem) -> ExtensionUI.List.Item {
        let tint: ExtensionUI.Color
        if item.origin == "ocr" {
            tint = .red
        } else if item.isFavorite {
            tint = .purple
        } else if item.kind == .word {
            tint = .blue
        } else {
            tint = .gray
        }

        var accessories: [ExtensionUI.List.Accessory] = []
        if item.isFavorite {
            accessories.append(.icon(.symbol("star.fill", tint: .purple), tooltip: "已收藏"))
        }
        if let pair = languagePairLabel(from: item.from, to: item.to) {
            accessories.append(.text(pair))
        }

        return ExtensionUI.List.Item(
            id: item.id,
            title: singleLine(item.source),
            subtitle: singleLine(item.result),
            image: .symbol("circle.fill", tint: tint),
            accessories: accessories.isEmpty ? nil : accessories,
            actions: historyActions(isFavorited: item.isFavorite)
        )
    }

    private static func originDisplayName(_ origin: String) -> String? {
        switch origin {
        case "ocr": "截图"
        case "selection": "划词"
        default: nil
        }
    }

    private static func isCurrentQueryFavorited(in state: EzdictScreenState) -> Bool {
        let trimmed = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return state.history.contains { $0.isFavorite && $0.source == trimmed }
    }

    // MARK: - Filters

    private static func targetLanguageFilter() -> ExtensionUI.Filter {
        ExtensionUI.Filter(
            title: "目标语言",
            options: targetLanguageOptions.map {
                ExtensionUI.Filter.Option(id: $0.rawValue, title: $0.displayName)
            }
        )
    }

    private static func historyFilter() -> ExtensionUI.Filter {
        ExtensionUI.Filter(
            title: "筛选",
            options: HistoryFilter.allCases.map {
                ExtensionUI.Filter.Option(id: $0.rawValue, title: $0.displayName)
            }
        )
    }

    // MARK: - Actions

    private static func translationActions(isFavorited: Bool, includeCompare: Bool) -> [ExtensionUI.Action] {
        var primaryGroup: [ExtensionUI.Action] = [
            ExtensionUI.Action(
                id: EzdictActionID.copyTranslation,
                title: "复制译文",
                image: .symbol("doc.on.doc")
            ),
            ExtensionUI.Action(
                id: EzdictActionID.speak,
                title: "朗读",
                image: .symbol("speaker.wave.2"),
                shortcut: shortcut("r", [.command])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.pasteTranslation,
                title: "粘贴回原应用",
                image: .symbol("doc.on.clipboard"),
                shortcut: shortcut("p", [.command, .shift])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.copySource,
                title: "复制原文",
                image: .symbol("text.quote"),
                shortcut: shortcut("c", [.command, .shift])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.toggleFavorite,
                title: isFavorited ? "取消收藏" : "收藏",
                image: .symbol(isFavorited ? "star.slash" : "star"),
                shortcut: shortcut("s", [.command])
            ),
        ]

        if includeCompare {
            primaryGroup.append(
                ExtensionUI.Action(
                    id: EzdictActionID.compareEngines,
                    title: "对比其他译文",
                    image: .symbol("rectangle.split.2x1"),
                    shortcut: shortcut("e", [.command])
                )
            )
        }

        primaryGroup.append(
            ExtensionUI.Action(
                id: EzdictActionID.retranslate,
                title: "重新翻译",
                image: .symbol("arrow.clockwise"),
                shortcut: shortcut("r", [.command, .shift])
            )
        )

        var actions = primaryGroup
        actions.append(
            .section(
                "更多",
                actions: [
                    ExtensionUI.Action(
                        id: EzdictActionID.captureOCR,
                        title: "截图翻译",
                        image: .symbol("viewfinder"),
                        shortcut: shortcut("o", [.command])
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.recognizeClipboard,
                        title: "识别剪贴板图片",
                        image: .symbol("photo"),
                        shortcut: shortcut("o", [.command, .shift])
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.backToHistory,
                        title: "返回历史",
                        image: .symbol("clock"),
                        shortcut: shortcut("b", [.command])
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.openModelSettings,
                        title: "模型设置",
                        image: .symbol("gearshape")
                    ),
                ]
            )
        )
        return actions
    }

    private static func historyActions(isFavorited: Bool) -> [ExtensionUI.Action] {
        [
            ExtensionUI.Action(
                id: EzdictActionID.copyTranslation,
                title: "复制译文",
                image: .symbol("doc.on.doc")
            ),
            ExtensionUI.Action(
                id: EzdictActionID.speak,
                title: "朗读",
                image: .symbol("speaker.wave.2"),
                shortcut: shortcut("r", [.command])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.pasteTranslation,
                title: "粘贴回原应用",
                image: .symbol("doc.on.clipboard"),
                shortcut: shortcut("p", [.command, .shift])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.copySource,
                title: "复制原文",
                image: .symbol("text.quote"),
                shortcut: shortcut("c", [.command, .shift])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.toggleFavorite,
                title: isFavorited ? "取消收藏" : "收藏",
                image: .symbol(isFavorited ? "star.slash" : "star"),
                shortcut: shortcut("s", [.command])
            ),
            .section(
                "更多",
                actions: [
                    ExtensionUI.Action(
                        id: EzdictActionID.captureOCR,
                        title: "截图翻译",
                        image: .symbol("viewfinder"),
                        shortcut: shortcut("o", [.command])
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.recognizeClipboard,
                        title: "识别剪贴板图片",
                        image: .symbol("photo"),
                        shortcut: shortcut("o", [.command, .shift])
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.openModelSettings,
                        title: "模型设置",
                        image: .symbol("gearshape")
                    ),
                    ExtensionUI.Action(
                        id: EzdictActionID.deleteHistory,
                        title: "删除记录",
                        image: .symbol("trash"),
                        shortcut: shortcut("x", [.control]),
                        role: .destructive
                    ),
                ]
            ),
        ]
    }

    private static func clipboardContextualActions() -> [ExtensionUI.Action] {
        [
            ExtensionUI.Action(
                id: EzdictActionID.translateClipboardImage,
                title: "翻译剪贴板图片",
                image: .symbol("photo")
            ),
            ExtensionUI.Action(
                id: EzdictActionID.captureOCR,
                title: "截图翻译",
                image: .symbol("viewfinder"),
                shortcut: shortcut("o", [.command])
            ),
            ExtensionUI.Action(
                id: EzdictActionID.openModelSettings,
                title: "模型设置",
                image: .symbol("gearshape")
            ),
        ]
    }

    private static func shortcut(
        _ key: String,
        _ modifiers: [ExtensionUI.Shortcut.Modifier]
    ) -> ExtensionUI.Shortcut? {
        ShortcutPolicy.validated(ExtensionUI.Shortcut(key: key, modifiers: modifiers))
    }
}
