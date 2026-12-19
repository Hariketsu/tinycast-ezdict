import Foundation

/// Parsed event from a single OpenAI-compatible Server-Sent Events line.
public enum SSEEvent: Equatable, Sendable {
    case delta(String)
    case reasoning(String)
    case done
    case ignore
    case error(String)
}

public enum OpenAIClientError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            "Invalid base URL: \(url)"
        case .httpError(let statusCode, let message):
            message.isEmpty ? "HTTP \(statusCode)" : "HTTP \(statusCode): \(message)"
        case .emptyResponse:
            "The model returned an empty response."
        case .invalidResponse:
            "Unexpected response from provider."
        }
    }
}

/// OpenAI-compatible streaming chat completions client supporting DeepSeek, OpenRouter,
/// Ollama, local proxies, and custom endpoints.
public struct OpenAICompatibleClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - URL Normalization

    public static func normalizeBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public static func endpointURL(baseURL: String, path: String) -> URL? {
        var base = normalizeBaseURL(baseURL)
        guard !base.isEmpty else { return nil }

        let cleanPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        if base.hasSuffix("/chat/completions") {
            base = String(base.dropLast("/chat/completions".count))
            while base.hasSuffix("/") {
                base.removeLast()
            }
        }

        let full: String
        if base.hasSuffix("/v1") {
            full = "\(base)/\(cleanPath)"
        } else {
            full = "\(base)/v1/\(cleanPath)"
        }
        return URL(string: full)
    }

    // MARK: - SSE Parsing

    public static func parseSSELine(_ line: String) -> SSEEvent {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix(":") else {
            return .ignore
        }
        guard trimmed.hasPrefix("data:") else {
            return .ignore
        }

        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            return .done
        }
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return .ignore
        }

        if let errorObj = object["error"] {
            if let dict = errorObj as? [String: Any], let message = dict["message"] as? String {
                return .error(message)
            }
            if let message = errorObj as? String {
                return .error(message)
            }
            return .error("Provider stream error")
        }

        guard let choices = object["choices"] as? [[String: Any]],
              let first = choices.first
        else {
            return .ignore
        }

        let delta = (first["delta"] as? [String: Any]) ?? (first["message"] as? [String: Any])
        guard let delta else { return .ignore }

        if let content = delta["content"] as? String, !content.isEmpty {
            return .delta(content)
        }
        if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
            return .reasoning(reasoning)
        }
        return .ignore
    }

    // MARK: - Streaming Translation

    public func streamTranslate(
        _ text: String,
        from source: EzdictLanguage,
        to target: EzdictLanguage,
        kind: QueryKind,
        style: TranslationStyle,
        config: EzdictConfig,
        apiKey: String?
    ) -> AsyncThrowingStream<TranslationResult, Error> {
        let session = self.session
        return AsyncThrowingStream { continuation in
            let task = Task {
                let start = ContinuousClock.now
                let engineLabel = config.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? config.provider.displayName
                    : config.model

                do {
                    guard let url = Self.endpointURL(baseURL: config.baseURL, path: "chat/completions") else {
                        throw OpenAIClientError.invalidURL(config.baseURL)
                    }

                    let useWordDictionary = kind == .word && config.showWordDictionary
                    let systemPrompt = useWordDictionary
                        ? TranslationPrompts.wordEntrySystemPrompt(from: source, to: target)
                        : TranslationPrompts.translationSystemPrompt(from: source, to: target, style: style)

                    let body = Self.buildChatBody(
                        model: config.model,
                        systemPrompt: systemPrompt,
                        userText: text,
                        stream: config.streamOutput,
                        maxTokens: config.maxTokens,
                        thinking: config.thinking,
                        provider: config.provider
                    )

                    var request = Self.makeRequest(url: url, method: "POST", apiKey: apiKey, timeout: 60)
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    if config.streamOutput {
                        let (bytes, response) = try await session.bytes(for: request)
                        guard let http = response as? HTTPURLResponse else {
                            throw OpenAIClientError.invalidResponse
                        }
                        guard (200...299).contains(http.statusCode) else {
                            let errorText = await Self.readErrorBody(from: bytes)
                            throw OpenAIClientError.httpError(
                                statusCode: http.statusCode,
                                message: Self.extractErrorMessage(from: errorText)
                            )
                        }

                        var accumulated = ""
                        var finished = false

                        for try await line in bytes.lines {
                            try Task.checkCancellation()
                            switch Self.parseSSELine(line) {
                            case .delta(let chunk):
                                accumulated.append(chunk)
                                let partial = Self.makeResult(
                                    accumulated: accumulated,
                                    engineLabel: engineLabel,
                                    from: source,
                                    to: target,
                                    useWordDictionary: useWordDictionary,
                                    elapsedMs: nil,
                                    isStreaming: true
                                )
                                continuation.yield(partial)
                            case .reasoning, .ignore:
                                continue
                            case .error(let message):
                                throw OpenAIClientError.httpError(statusCode: http.statusCode, message: message)
                            case .done:
                                finished = true
                            }
                            if finished { break }
                        }

                        try Task.checkCancellation()
                        guard !accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw OpenAIClientError.emptyResponse
                        }

                        let elapsedMs = Self.elapsedMilliseconds(since: start)
                        let final = Self.makeResult(
                            accumulated: accumulated,
                            engineLabel: engineLabel,
                            from: source,
                            to: target,
                            useWordDictionary: useWordDictionary,
                            elapsedMs: elapsedMs,
                            isStreaming: false
                        )
                        continuation.yield(final)
                        continuation.finish()
                    } else {
                        let (data, response) = try await session.data(for: request)
                        guard let http = response as? HTTPURLResponse else {
                            throw OpenAIClientError.invalidResponse
                        }
                        guard (200...299).contains(http.statusCode) else {
                            let errorText = String(data: data, encoding: .utf8) ?? ""
                            throw OpenAIClientError.httpError(
                                statusCode: http.statusCode,
                                message: Self.extractErrorMessage(from: errorText)
                            )
                        }
                        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let choices = json["choices"] as? [[String: Any]],
                              let message = choices.first?["message"] as? [String: Any],
                              let content = message["content"] as? String,
                              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        else {
                            throw OpenAIClientError.emptyResponse
                        }

                        let elapsedMs = Self.elapsedMilliseconds(since: start)
                        let final = Self.makeResult(
                            accumulated: content,
                            engineLabel: engineLabel,
                            from: source,
                            to: target,
                            useWordDictionary: useWordDictionary,
                            elapsedMs: elapsedMs,
                            isStreaming: false
                        )
                        continuation.yield(final)
                        continuation.finish()
                    }
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Model Discovery & Connection Check

    public func fetchModels(baseURL: String, apiKey: String?) async throws -> [String] {
        guard let url = Self.endpointURL(baseURL: baseURL, path: "models") else {
            throw OpenAIClientError.invalidURL(baseURL)
        }
        let request = Self.makeRequest(url: url, method: "GET", apiKey: apiKey, timeout: 15)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errorText = String(data: data, encoding: .utf8) ?? ""
            throw OpenAIClientError.httpError(
                statusCode: http.statusCode,
                message: Self.extractErrorMessage(from: errorText)
            )
        }

        struct ModelsResponse: Decodable {
            struct ModelItem: Decodable {
                let id: String
            }
            let data: [ModelItem]
        }

        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
        return Array(Set(decoded.data.map(\.id))).sorted()
    }

    /// Sends a minimal completion request and returns round-trip latency in milliseconds.
    public func testConnection(baseURL: String, apiKey: String?, model: String) async throws -> Int {
        guard let url = Self.endpointURL(baseURL: baseURL, path: "chat/completions") else {
            throw OpenAIClientError.invalidURL(baseURL)
        }
        let start = ContinuousClock.now
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "hi"]],
            "max_tokens": 1,
            "stream": false,
        ]
        var request = Self.makeRequest(url: url, method: "POST", apiKey: apiKey, timeout: 20)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errorText = String(data: data, encoding: .utf8) ?? ""
            throw OpenAIClientError.httpError(
                statusCode: http.statusCode,
                message: Self.extractErrorMessage(from: errorText)
            )
        }
        return Self.elapsedMilliseconds(since: start)
    }

    // MARK: - Helpers

    private static func buildChatBody(
        model: String,
        systemPrompt: String,
        userText: String,
        stream: Bool,
        maxTokens: Int?,
        thinking: ThinkingLevel,
        provider: ProviderID
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userText],
            ],
            "stream": stream,
        ]
        if let maxTokens, maxTokens > 0 {
            body["max_tokens"] = maxTokens
        }
        switch thinking {
        case .off:
            if provider == .deepseek {
                body["thinking"] = ["type": "disabled"]
            }
        case .low, .medium, .high:
            body["reasoning_effort"] = thinking.rawValue
        }
        return body
    }

    private static func makeResult(
        accumulated: String,
        engineLabel: String,
        from source: EzdictLanguage,
        to target: EzdictLanguage,
        useWordDictionary: Bool,
        elapsedMs: Int?,
        isStreaming: Bool
    ) -> TranslationResult {
        if useWordDictionary {
            if let entry = WordEntryStreamParser.parse(accumulated) {
                let displayText = entry.translation.isEmpty ? entry.headword : entry.translation
                return TranslationResult(
                    engine: .llm,
                    engineLabel: engineLabel,
                    from: source,
                    to: target,
                    text: displayText,
                    wordEntry: entry,
                    note: entry.note,
                    elapsedMs: elapsedMs,
                    isStreaming: isStreaming
                )
            }
            return TranslationResult(
                engine: .llm,
                engineLabel: engineLabel,
                from: source,
                to: target,
                text: isStreaming ? "" : accumulated.trimmingCharacters(in: .whitespacesAndNewlines),
                wordEntry: nil,
                elapsedMs: elapsedMs,
                isStreaming: isStreaming
            )
        }

        return TranslationResult(
            engine: .llm,
            engineLabel: engineLabel,
            from: source,
            to: target,
            text: accumulated.trimmingCharacters(in: .whitespacesAndNewlines),
            wordEntry: nil,
            elapsedMs: elapsedMs,
            isStreaming: isStreaming
        )
    }

    private static func makeRequest(
        url: URL,
        method: String,
        apiKey: String?,
        timeout: TimeInterval
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func readErrorBody(from bytes: URLSession.AsyncBytes) async -> String {
        var data = Data()
        let maxBytes = 8192
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= maxBytes { break }
            }
        } catch {
            // Return whatever partial body we received.
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func extractErrorMessage(from rawBody: String) -> String {
        let trimmed = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let errorDict = json["error"] as? [String: Any],
               let message = errorDict["message"] as? String
            {
                return message
            }
            if let message = json["message"] as? String {
                return message
            }
            if let errorString = json["error"] as? String {
                return errorString
            }
        }
        return String(trimmed.prefix(240))
    }

    private static func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        let (seconds, attoseconds) = duration.components
        return Int(seconds * 1000) + Int(attoseconds / 1_000_000_000_000_000)
    }
}
