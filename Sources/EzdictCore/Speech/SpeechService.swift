import AVFoundation
import Foundation

/// Thin MainActor wrapper around `AVSpeechSynthesizer` for word and text pronunciation.
@MainActor
public final class SpeechService {
    private let synthesizer = AVSpeechSynthesizer()

    public init() {}

    public var isSpeaking: Bool {
        synthesizer.isSpeaking
    }

    public func speak(_ text: String, language: EzdictLanguage) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stop()

        let utterance = AVSpeechUtterance(string: trimmed)
        let targetLanguage = language == .auto ? LanguageDetector.detect(trimmed) : language
        let bcp47 = targetLanguage.bcp47

        if let exact = AVSpeechSynthesisVoice(language: bcp47) {
            utterance.voice = exact
        } else {
            let prefix = bcp47.split(separator: "-").first.map(String.init) ?? bcp47
            utterance.voice = AVSpeechSynthesisVoice.speechVoices().first {
                $0.language.lowercased().hasPrefix(prefix.lowercased())
            }
        }

        synthesizer.speak(utterance)
    }

    public func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}
