import Foundation
import NaturalLanguage

/// Language detection, query classification, and target-language routing.
public enum LanguageDetector {
    private static let sentencePunctuation = CharacterSet(charactersIn: ".?!,;:。？！，；：")

    /// Returns `true` for short word or phrase lookups that should use the split dictionary view.
    public static func isWordQuery(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains(where: \.isNewline) { return false }
        if trimmed.unicodeScalars.contains(where: { sentencePunctuation.contains($0) }) {
            return false
        }

        let cjkCount = trimmed.unicodeScalars.reduce(into: 0) { count, scalar in
            if isEastAsianScript(scalar) {
                count += 1
            }
        }

        let tokens = trimmed
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }

        if cjkCount > 0 {
            return cjkCount <= 5 && tokens.count <= 3
        }

        guard tokens.count <= 3 else { return false }
        return trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) })
    }

    /// Detects the source language using fast script heuristics for CJK/Kana/Hangul
    /// and `NLLanguageRecognizer` for Latin and longer inputs.
    public static func detect(_ text: String) -> EzdictLanguage {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .auto }

        var hasKana = false
        var hasHangul = false
        var hasHan = false
        var hasLatinLetter = false

        for scalar in trimmed.unicodeScalars {
            if isKana(scalar) {
                hasKana = true
            } else if isHangul(scalar) {
                hasHangul = true
            } else if isHan(scalar) {
                hasHan = true
            } else if (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
            {
                hasLatinLetter = true
            }
        }

        // Check Kana before Han because Japanese mixes Kanji with Hiragana/Katakana.
        if hasKana { return .ja }
        if hasHangul { return .ko }
        if hasHan { return .zhHans }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        if let dominant = recognizer.dominantLanguage,
           let mapped = map(dominant)
        {
            return mapped
        }

        return hasLatinLetter ? .en : .auto
    }

    /// Chooses the target language: if `source` matches `primary`, flip to `second`; otherwise use `primary`.
    public static func resolveTarget(
        for source: EzdictLanguage,
        primary: EzdictLanguage,
        second: EzdictLanguage
    ) -> EzdictLanguage {
        source == primary ? second : primary
    }

    // MARK: - Helpers

    private static func map(_ language: NLLanguage) -> EzdictLanguage? {
        switch language {
        case .simplifiedChinese, .traditionalChinese: .zhHans
        case .english: .en
        case .japanese: .ja
        case .korean: .ko
        case .french: .fr
        case .german: .de
        case .spanish: .es
        default: nil
        }
    }

    private static func isEastAsianScript(_ scalar: Unicode.Scalar) -> Bool {
        isHan(scalar) || isKana(scalar) || isHangul(scalar)
    }

    private static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x20000...0x2A6DF).contains(v)
            || (0xF900...0xFAFF).contains(v)
    }

    private static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x3040...0x309F).contains(v) // Hiragana
            || (0x30A0...0x30FF).contains(v) // Katakana
            || (0x31F0...0x31FF).contains(v) // Katakana Phonetic Extensions
            || (0xFF65...0xFF9F).contains(v) // Halfwidth Katakana
    }

    private static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0xAC00...0xD7AF).contains(v) // Hangul Syllables
            || (0x1100...0x11FF).contains(v) // Hangul Jamo
            || (0x3130...0x318F).contains(v) // Hangul Compatibility Jamo
    }
}
