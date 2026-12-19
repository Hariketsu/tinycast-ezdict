import Foundation
#if canImport(Translation)
import Translation
#endif

/// Offline translation service backed by macOS 26's `Translation` framework.
/// Returns `nil` cleanly when the requested language pair is not installed or unavailable.
public struct AppleTranslateService: Sendable {
    public init() {}

    public func translate(
        _ text: String,
        from source: EzdictLanguage,
        to target: EzdictLanguage
    ) async -> TranslationResult? {
        #if canImport(Translation)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let resolvedSource = source == .auto ? LanguageDetector.detect(trimmed) : source
        guard resolvedSource != .auto, resolvedSource != target, target != .auto else {
            return nil
        }

        if #available(macOS 26.0, *) {
            let sourceLang = Locale.Language(identifier: resolvedSource.bcp47)
            let targetLang = Locale.Language(identifier: target.bcp47)

            let availability = LanguageAvailability()
            let status = await availability.status(from: sourceLang, to: targetLang)
            guard status == .installed else {
                return nil
            }

            let start = ContinuousClock.now
            do {
                let session = TranslationSession(installedSource: sourceLang, target: targetLang)
                let response = try await session.translate(trimmed)
                let output = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !output.isEmpty else { return nil }

                let duration = start.duration(to: .now)
                let (seconds, attoseconds) = duration.components
                let elapsedMs = Int(seconds * 1000) + Int(attoseconds / 1_000_000_000_000_000)

                return TranslationResult(
                    engine: .apple,
                    from: resolvedSource,
                    to: target,
                    text: output,
                    elapsedMs: elapsedMs
                )
            } catch {
                return nil
            }
        } else {
            return nil
        }
        #else
        return nil
        #endif
    }
}
