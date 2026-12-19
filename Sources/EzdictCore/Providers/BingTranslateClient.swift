import Foundation

/// Lightweight key-less fallback client for Bing/Edge translation.
/// Uses a short timeout (`<= 6s`) and returns `nil` on any failure.
public actor BingTranslateClient {
    private static let authURL = URL(string: "https://edge.microsoft.com/translate/auth")!
    private static let translateEndpoint = "https://api-edge.cognitive.microsofttranslator.com/translate"
    private static let requestTimeout: TimeInterval = 5.0
    private static let tokenLifetime: TimeInterval = 8 * 60

    private let session: URLSession
    private var cachedToken: String?
    private var tokenExpiresAt: Date?

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func translate(
        _ text: String,
        from source: EzdictLanguage,
        to target: EzdictLanguage
    ) async -> TranslationResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, target != .auto else { return nil }

        let start = ContinuousClock.now
        guard let token = await fetchToken() else {
            return nil
        }

        var components = URLComponents(string: Self.translateEndpoint)
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "api-version", value: "3.0"),
            URLQueryItem(name: "to", value: target.bingCode),
        ]
        if source != .auto {
            queryItems.append(URLQueryItem(name: "from", value: source.bingCode))
        }
        components?.queryItems = queryItems
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let payload = [["Text": trimmed]]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }
        request.httpBody = body

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 401 || http.statusCode == 403 {
                cachedToken = nil
                tokenExpiresAt = nil
                return nil
            }
            guard (200...299).contains(http.statusCode),
                  let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = items.first,
                  let translations = first["translations"] as? [[String: Any]],
                  let translatedText = translations.first?["text"] as? String
            else {
                return nil
            }

            let output = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !output.isEmpty else { return nil }

            let detectedSource: EzdictLanguage
            if source == .auto,
               let detected = first["detectedLanguage"] as? [String: Any],
               let code = detected["language"] as? String
            {
                detectedSource = Self.mapBingCode(code) ?? source
            } else {
                detectedSource = source
            }

            let duration = start.duration(to: .now)
            let (seconds, attoseconds) = duration.components
            let elapsedMs = Int(seconds * 1000) + Int(attoseconds / 1_000_000_000_000_000)

            return TranslationResult(
                engine: .bing,
                from: detectedSource,
                to: target,
                text: output,
                elapsedMs: elapsedMs
            )
        } catch {
            return nil
        }
    }

    private func fetchToken() async -> String? {
        if let token = cachedToken, let expiry = tokenExpiresAt, Date() < expiry {
            return token
        }

        var request = URLRequest(url: Self.authURL)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.requestTimeout

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !token.isEmpty
            else {
                return nil
            }
            cachedToken = token
            tokenExpiresAt = Date().addingTimeInterval(Self.tokenLifetime)
            return token
        } catch {
            return nil
        }
    }

    private static func mapBingCode(_ code: String) -> EzdictLanguage? {
        let lower = code.lowercased()
        if lower.hasPrefix("zh") { return .zhHans }
        if lower.hasPrefix("en") { return .en }
        if lower.hasPrefix("ja") { return .ja }
        if lower.hasPrefix("ko") { return .ko }
        if lower.hasPrefix("fr") { return .fr }
        if lower.hasPrefix("de") { return .de }
        if lower.hasPrefix("es") { return .es }
        return nil
    }
}
