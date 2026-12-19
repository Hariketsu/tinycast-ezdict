import EzdictCore
import Foundation
import TinycastProtocol

/// Primary runtime coordinator handling Tinycast `ToExtension` messages and rendering screens.
actor EzdictApp {
    private enum ScreenMode: Equatable {
        case history
        case wordLookup
        case translationDetail
        case modelSettings
    }

    private let transport: IPCTransport
    private let services: any EzdictRuntimeServices

    private var startInfo: ExtensionWire.Start?
    private var screenToken: UUID?
    private var activeCommand: String = EzdictCommandID.translate
    private var mode: ScreenMode = .history

    private var state = EzdictScreenState()
    private var config = EzdictConfig()
    private var apiKeyPresent = false
    private var availableModels: [String] = []
    private var isTestingConnection = false
    private var settingsStatusMessage: String?
    private var formDraft = EzdictConfig()
    private var formDraftAPIKey: String?

    private var activeTranslationTask: Task<Void, Never>?
    private var pendingRenderTask: Task<Void, Never>?
    private var lastTranslationGeneration = 0

    init(transport: IPCTransport, services: any EzdictRuntimeServices) {
        self.transport = transport
        self.services = services
    }

    func run() async {
        transport.startReading()
        for await message in transport.incoming {
            await handle(message)
            if case .stop = message {
                break
            }
        }
        await shutdown()
    }

    // MARK: - Message Routing

    private func handle(_ message: ExtensionWire.ToExtension) async {
        switch message {
        case .start(let start):
            await handleStart(start)
        case .screen(let screen):
            screenToken = screen.token
        case .event(let event):
            await handleEvent(event)
        case .reply:
            // Replies are resolved directly on IPCTransport's reader thread.
            break
        case .stop:
            await shutdown()
        }
    }

    private func handleStart(_ start: ExtensionWire.Start) async {
        startInfo = start
        activeCommand = start.command

        let loaded = await services.loadConfig(preferences: start.preferences, dataFolder: start.dataFolder)
        config = loaded.config
        apiKeyPresent = loaded.apiKeyPresent
        formDraft = config
        formDraftAPIKey = nil

        state.targetLanguage = config.primaryTarget
        state.style = config.defaultStyle
        state.activeModelLabel = config.model.isEmpty ? config.provider.displayName : config.model
        state.history = await services.loadHistory(dataFolder: start.dataFolder)

        switch start.command {
        case EzdictCommandID.translateSelection:
            await handleTranslateSelection()
        case EzdictCommandID.modelSettings:
            mode = .modelSettings
            renderCurrentScreenNow()
        default:
            if shouldAutoTranslateClipboardImage(from: start) {
                mode = .history
                renderCurrentScreenNow()
                await handleOCR(call: .recognizeClipboardImage)
                return
            }
            let initialQuery = extractInitialQuery(from: start)
            if let initialQuery, !initialQuery.isEmpty {
                await startTranslation(query: initialQuery, origin: "text")
            } else {
                state.hasClipboardImage = await services.hasClipboardImage()
                mode = .history
                renderCurrentScreenNow()
            }
        }
    }

    private func shouldAutoTranslateClipboardImage(from start: ExtensionWire.Start) -> Bool {
        guard let raw = start.launchContext,
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return (json["clipboardImage"] as? Bool) == true
    }

    private func handleTranslateSelection() async {
        do {
            let reply = try await transport.request(.selectedText)
            if case .success(.text(let rawText)) = reply.result {
                let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    _ = try? await transport.request(
                        .launch(
                            command: EzdictCommandID.translate,
                            arguments: ["query": text],
                            context: nil,
                            inBackground: false
                        )
                    )
                    transport.sendFinish()
                    return
                }
            }
            transport.sendFinish(hud: "未选中文字")
        } catch {
            transport.sendFinish(hud: "无法读取选中文字")
        }
    }

    private func handleEvent(_ event: ExtensionWire.Event) async {
        switch event.input {
        case .search(let text, let filterID):
            await handleSearch(text: text, filterID: filterID)
        case .loadPreview(let request):
            handleLoadPreview(request)
        case .select(let itemID):
            state.selectedResultID = itemID
        case .action(let actionID):
            await handleAction(actionID, targetItemID: state.selectedResultID)
        case .previewAction(let actionID, let request):
            await handleAction(actionID, targetItemID: request.itemID)
        case .formChange(let fieldID, let value):
            handleFormChange(fieldID: fieldID, value: value)
        case .formBlur:
            break
        case .submit(let actionID, let values):
            await handleFormSubmit(actionID: actionID, values: values)
        case .loadPage, .loadImage, .rightClick:
            break
        }
    }

    // MARK: - Search & Preview

    private func handleSearch(text: String, filterID: String?) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        switch mode {
        case .history:
            if let filterID, let filter = HistoryFilter(rawValue: filterID) {
                state.historyFilter = filter
            }
            state.query = text
            renderCurrentScreenNow()

        case .wordLookup, .translationDetail:
            var targetChanged = false
            if let filterID, let lang = EzdictLanguage(rawValue: filterID), lang != state.targetLanguage {
                state.targetLanguage = lang
                targetChanged = true
            }
            if trimmed.isEmpty {
                cancelActiveTranslation()
                state.query = ""
                state.results = []
                state.isLoading = false
                state.hasClipboardImage = await services.hasClipboardImage()
                mode = .history
                renderCurrentScreenNow()
                return
            }
            if trimmed != state.query || targetChanged {
                await startTranslation(query: trimmed, origin: "text")
            }

        case .modelSettings:
            break
        }
    }

    private func handleLoadPreview(_ request: ExtensionWire.PreviewRequest?) {
        guard let request else { return }
        let detail: ExtensionUI.Detail?

        switch mode {
        case .history:
            if request.itemID == ScreenBuilders.clipboardImageItemID {
                detail = ScreenBuilders.clipboardImagePreviewDetail()
            } else if let item = state.history.first(where: { $0.id == request.itemID }) {
                detail = ScreenBuilders.previewDetail(for: item)
            } else {
                detail = nil
            }
        case .wordLookup, .translationDetail:
            let pairs = ScreenBuilders.resultItemIDs(for: state.results)
            if let match = pairs.first(where: { $0.id == request.itemID }) {
                let favorited = state.history.contains { $0.isFavorite && $0.source == state.query }
                detail = ScreenBuilders.previewDetail(
                    for: match.result,
                    modelLabel: state.activeModelLabel,
                    isFavorited: favorited
                )
            } else {
                detail = nil
            }
        case .modelSettings:
            detail = nil
        }

        transport.sendPreview(
            ExtensionWire.PreviewReply(
                request: request,
                screenToken: screenToken,
                detail: detail
            )
        )
    }

    // MARK: - Translation Execution

    private func startTranslation(
        query: String,
        origin: String,
        forceCompareAllEngines: Bool = false
    ) async {
        cancelActiveTranslation()
        lastTranslationGeneration += 1
        let generation = lastTranslationGeneration

        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        let detected = await services.detectLanguage(of: cleaned)
        let kind = await services.classifyQuery(cleaned)
        let resolvedTarget = resolveTargetLanguage(from: detected, currentTarget: state.targetLanguage)

        state.query = cleaned
        state.fromLanguage = detected
        state.targetLanguage = resolvedTarget
        state.queryKind = kind
        state.results = []
        state.selectedResultID = nil
        state.isLoading = true
        state.statusMessage = nil

        if forceCompareAllEngines || (kind == .word && config.showWordDictionary) {
            mode = .wordLookup
        } else {
            mode = .translationDetail
        }
        renderCurrentScreenNow()

        let request = TranslationRequest(
            query: cleaned,
            from: detected,
            target: resolvedTarget,
            style: state.style,
            kind: kind,
            config: config,
            forceCompareAllEngines: forceCompareAllEngines
        )

        let stream = services.translateStream(request: request)
        let dataFolder = startInfo?.dataFolder
        let currentConfig = config

        activeTranslationTask = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled else { return }
                await self?.applyTranslationEvent(
                    event,
                    generation: generation,
                    origin: origin,
                    dataFolder: dataFolder,
                    autoSpeakWord: currentConfig.autoSpeakWord && kind == .word
                )
            }
            guard !Task.isCancelled else { return }
            await self?.finishTranslation(generation: generation)
        }
    }

    private func applyTranslationEvent(
        _ event: TranslationEvent,
        generation: Int,
        origin: String,
        dataFolder: URL?,
        autoSpeakWord: Bool
    ) async {
        guard generation == lastTranslationGeneration else { return }

        switch event {
        case .partial(let result):
            upsertResult(result)
            scheduleCoalescedRender()

        case .completed(let result):
            upsertResult(result)
            if result.engine == .llm, !result.text.isEmpty, let dataFolder {
                let item = HistoryItem(
                    source: state.query,
                    result: result.text,
                    from: result.from,
                    to: result.to,
                    kind: state.queryKind,
                    origin: origin
                )
                await services.saveHistoryItem(item, dataFolder: dataFolder)
                state.history = await services.loadHistory(dataFolder: dataFolder)
            }
            if autoSpeakWord, result.engine == .llm {
                await services.speak(text: state.query, language: state.fromLanguage)
            }
            scheduleCoalescedRender()

        case .failed(let engine, let message):
            let failedResult = TranslationResult(
                engine: engine,
                from: state.fromLanguage,
                to: state.targetLanguage,
                text: "",
                isStreaming: false,
                errorMessage: message
            )
            upsertResult(failedResult)
            scheduleCoalescedRender()
        }
    }

    private func finishTranslation(generation: Int) {
        guard generation == lastTranslationGeneration else { return }
        state.isLoading = false
        renderCurrentScreenNow()
    }

    private func upsertResult(_ result: TranslationResult) {
        if let index = state.results.firstIndex(where: { $0.engine == result.engine }) {
            state.results[index] = result
        } else {
            state.results.append(result)
        }
    }

    private func resolveTargetLanguage(
        from detected: EzdictLanguage,
        currentTarget: EzdictLanguage
    ) -> EzdictLanguage {
        if detected != .auto && detected == currentTarget {
            return detected == config.primaryTarget ? config.secondTarget : config.primaryTarget
        }
        return currentTarget
    }

    // MARK: - Actions

    private func handleAction(_ actionID: String, targetItemID: String?) async {
        switch actionID {
        case EzdictActionID.copyTranslation:
            if let text = resolvedTranslationText(for: targetItemID), !text.isEmpty {
                _ = try? await transport.request(.copy(text: text))
                _ = try? await transport.request(.showHUD("已复制译文"))
            }

        case EzdictActionID.pasteTranslation:
            if let text = resolvedTranslationText(for: targetItemID), !text.isEmpty {
                _ = try? await transport.request(.paste(text: text))
            }

        case EzdictActionID.copySource:
            if let text = resolvedSourceText(for: targetItemID), !text.isEmpty {
                _ = try? await transport.request(.copy(text: text))
                _ = try? await transport.request(.showHUD("已复制原文"))
            }

        case EzdictActionID.speak:
            if let text = resolvedSourceText(for: targetItemID), !text.isEmpty {
                await services.speak(text: text, language: state.fromLanguage)
            }

        case EzdictActionID.toggleFavorite:
            await handleToggleFavorite(targetItemID: targetItemID)

        case EzdictActionID.compareEngines:
            if !state.query.isEmpty {
                await startTranslation(query: state.query, origin: "text", forceCompareAllEngines: true)
            }

        case EzdictActionID.retranslate:
            if !state.query.isEmpty {
                await startTranslation(query: state.query, origin: "text", forceCompareAllEngines: mode == .wordLookup)
            } else if let text = resolvedSourceText(for: targetItemID), !text.isEmpty {
                await startTranslation(query: text, origin: "text")
            }

        case EzdictActionID.cycleStyle:
            let all = TranslationStyle.allCases
            if let idx = all.firstIndex(of: state.style) {
                state.style = all[(idx + 1) % all.count]
            }
            if !state.query.isEmpty {
                await startTranslation(query: state.query, origin: "text")
            }

        case EzdictActionID.cycleLanguage:
            let targets = EzdictLanguage.allCases.filter { $0 != .auto }
            if let idx = targets.firstIndex(of: state.targetLanguage) {
                state.targetLanguage = targets[(idx + 1) % targets.count]
            }
            if !state.query.isEmpty {
                await startTranslation(query: state.query, origin: "text")
            }

        case EzdictActionID.captureOCR:
            await handleOCR(call: .recognizeScreenRegion)

        case EzdictActionID.recognizeClipboard, EzdictActionID.translateClipboardImage:
            await handleOCR(call: .recognizeClipboardImage)

        case EzdictActionID.openInEudic:
            if let text = resolvedSourceText(for: targetItemID), !text.isEmpty {
                let opened = await services.openInEudic(text: text)
                if !opened {
                    _ = try? await transport.request(.showHUD("未安装欧路词典"))
                }
            }

        case EzdictActionID.openModelSettings:
            _ = try? await transport.request(
                .launch(command: EzdictCommandID.modelSettings, arguments: [:], context: nil, inBackground: false)
            )

        case EzdictActionID.deleteHistory:
            await handleDeleteHistory(targetItemID: targetItemID)

        case EzdictActionID.backToHistory:
            cancelActiveTranslation()
            state.query = ""
            state.results = []
            state.selectedResultID = nil
            state.isLoading = false
            state.hasClipboardImage = await services.hasClipboardImage()
            mode = .history
            renderCurrentScreenNow()

        default:
            break
        }
    }

    private func handleOCR(call: ExtensionWire.HostCall) async {
        do {
            let reply = try await transport.request(call)
            if case .success(.text(let rawText)) = reply.result {
                let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    await startTranslation(query: text, origin: "ocr")
                    return
                }
            }
            _ = try? await transport.request(.showHUD("未识别到文字"))
        } catch {
            _ = try? await transport.request(.showHUD("识别失败"))
        }
    }

    private func handleToggleFavorite(targetItemID: String?) async {
        guard let dataFolder = startInfo?.dataFolder else { return }
        if mode == .history, let id = targetItemID, state.history.contains(where: { $0.id == id }) {
            let favored = await services.toggleFavorite(id: id, dataFolder: dataFolder)
            state.history = await services.loadHistory(dataFolder: dataFolder)
            _ = try? await transport.request(.showHUD(favored ? "已收藏" : "已取消收藏"))
            renderCurrentScreenNow()
            return
        }

        if let existing = state.history.first(where: { $0.source == state.query }) {
            let favored = await services.toggleFavorite(id: existing.id, dataFolder: dataFolder)
            state.history = await services.loadHistory(dataFolder: dataFolder)
            _ = try? await transport.request(.showHUD(favored ? "已收藏" : "已取消收藏"))
            renderCurrentScreenNow()
        }
    }

    private func handleDeleteHistory(targetItemID: String?) async {
        guard let dataFolder = startInfo?.dataFolder,
              let id = targetItemID,
              id != ScreenBuilders.clipboardImageItemID else {
            return
        }
        await services.deleteHistoryItem(id: id, dataFolder: dataFolder)
        state.history = await services.loadHistory(dataFolder: dataFolder)
        state.selectedResultID = nil
        renderCurrentScreenNow()
    }

    private func resolvedTranslationText(for itemID: String?) -> String? {
        if mode == .history {
            if let itemID, let item = state.history.first(where: { $0.id == itemID }) {
                return item.result
            }
            return state.history.first?.result
        }
        if let itemID {
            let pairs = ScreenBuilders.resultItemIDs(for: state.results)
            if let match = pairs.first(where: { $0.id == itemID }) {
                return match.result.wordEntry?.translation ?? match.result.text
            }
        }
        let selected = ScreenBuilders.selectedResult(in: state)
        return selected?.wordEntry?.translation ?? selected?.text
    }

    private func resolvedSourceText(for itemID: String?) -> String? {
        if mode == .history {
            if let itemID, let item = state.history.first(where: { $0.id == itemID }) {
                return item.source
            }
            return state.query.isEmpty ? state.history.first?.source : state.query
        }
        return state.query
    }

    // MARK: - Model Settings Form

    private func handleFormChange(fieldID: String, value: ExtensionUI.Form.Value) {
        switch (fieldID, value) {
        case ("provider", .text(let raw)):
            guard let provider = ProviderID(rawValue: raw) else { return }
            formDraft.provider = provider
            formDraft.baseURL = provider.defaultBaseURL
            formDraft.model = provider.defaultModel
            availableModels = []
            settingsStatusMessage = nil
            renderCurrentScreenNow()
        case ("thinking", .text(let raw)):
            if let thinking = ThinkingLevel(rawValue: raw) {
                formDraft.thinking = thinking
            }
        case ("baseURL", .text(let raw)):
            formDraft.baseURL = raw
        case ("model", .text(let raw)):
            formDraft.model = raw
        case ("apiKey", .text(let raw)):
            formDraftAPIKey = raw
        case ("showWordDictionary", .bool(let flag)):
            formDraft.showWordDictionary = flag
        case ("streamOutput", .bool(let flag)):
            formDraft.streamOutput = flag
        case ("autoSpeakWord", .bool(let flag)):
            formDraft.autoSpeakWord = flag
        default:
            break
        }
    }

    private func handleFormSubmit(
        actionID: String,
        values: [String: ExtensionUI.Form.Value]
    ) async {
        applyFormValues(values)

        if actionID == EzdictActionID.testConnection {
            isTestingConnection = true
            settingsStatusMessage = nil
            renderCurrentScreenNow()
            do {
                let models = try await services.testConnection(config: formDraft, apiKey: formDraftAPIKey)
                availableModels = models
                if formDraft.model.isEmpty, let first = models.first {
                    formDraft.model = first
                }
                settingsStatusMessage = models.isEmpty ? "连接成功" : "连接成功，已加载 \(models.count) 个模型"
            } catch {
                settingsStatusMessage = error.localizedDescription
            }
            isTestingConnection = false
            renderCurrentScreenNow()
            return
        }

        guard let dataFolder = startInfo?.dataFolder else { return }
        do {
            apiKeyPresent = try await services.saveConfig(formDraft, apiKey: formDraftAPIKey, dataFolder: dataFolder)
            config = formDraft
            formDraftAPIKey = nil
            state.activeModelLabel = config.model.isEmpty ? config.provider.displayName : config.model
            settingsStatusMessage = "已保存"
            _ = try? await transport.request(.showHUD("已保存设置"))
            renderCurrentScreenNow()
        } catch {
            settingsStatusMessage = error.localizedDescription
            renderCurrentScreenNow()
        }
    }

    private func applyFormValues(_ values: [String: ExtensionUI.Form.Value]) {
        if case .text(let raw) = values["provider"], let provider = ProviderID(rawValue: raw) {
            formDraft.provider = provider
        }
        if case .text(let raw) = values["thinking"], let thinking = ThinkingLevel(rawValue: raw) {
            formDraft.thinking = thinking
        }
        if case .text(let raw) = values["baseURL"] {
            formDraft.baseURL = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if case .text(let raw) = values["model"] {
            formDraft.model = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if case .text(let raw) = values["apiKey"], !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            formDraftAPIKey = raw
        }
        if case .bool(let flag) = values["showWordDictionary"] {
            formDraft.showWordDictionary = flag
        }
        if case .bool(let flag) = values["streamOutput"] {
            formDraft.streamOutput = flag
        }
        if case .bool(let flag) = values["autoSpeakWord"] {
            formDraft.autoSpeakWord = flag
        }
    }

    // MARK: - Rendering & Coalescing (50ms)

    private func scheduleCoalescedRender() {
        guard pendingRenderTask == nil else { return }
        pendingRenderTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            await self?.flushCoalescedRender()
        }
    }

    private func flushCoalescedRender() {
        pendingRenderTask = nil
        renderCurrentScreenNow()
    }

    private func renderCurrentScreenNow() {
        pendingRenderTask?.cancel()
        pendingRenderTask = nil

        let ui: ExtensionUI
        switch mode {
        case .history:
            ui = .list(ScreenBuilders.historyList(state: state))
        case .wordLookup:
            ui = .list(ScreenBuilders.wordLookupList(state: state))
        case .translationDetail:
            ui = .detail(ScreenBuilders.translationDetail(state: state))
        case .modelSettings:
            ui = .form(
                ScreenBuilders.modelSettingsForm(
                    config: formDraft,
                    apiKeyPresent: apiKeyPresent,
                    availableModels: availableModels,
                    statusMessage: settingsStatusMessage,
                    isTesting: isTestingConnection
                )
            )
        }
        transport.sendRender(ui: ui, screenToken: screenToken)
    }

    // MARK: - Helpers

    private func extractInitialQuery(from start: ExtensionWire.Start) -> String? {
        if let arg = start.arguments?["query"]?.trimmingCharacters(in: .whitespacesAndNewlines), !arg.isEmpty {
            return arg
        }
        if let context = start.launchContext?.trimmingCharacters(in: .whitespacesAndNewlines), !context.isEmpty {
            return context
        }
        return nil
    }

    private func cancelActiveTranslation() {
        activeTranslationTask?.cancel()
        activeTranslationTask = nil
        pendingRenderTask?.cancel()
        pendingRenderTask = nil
    }

    private func shutdown() async {
        cancelActiveTranslation()
        await services.stopSpeaking()
        transport.close()
    }
}
