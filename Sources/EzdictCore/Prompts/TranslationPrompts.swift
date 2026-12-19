import Foundation

/// System prompts and incremental JSON parser for LLM translation and dictionary lookups.
public enum TranslationPrompts {
    /// Builds a calm, translation-only system prompt for prose or sentence translation.
    public static func translationSystemPrompt(
        from: EzdictLanguage,
        to: EzdictLanguage,
        style: TranslationStyle
    ) -> String {
        let sourceInstruction = from == .auto
            ? "Detect the source language automatically"
            : "Translate from \(from.displayName)"

        let styleGuidance: String = switch style {
        case .natural:
            "Use natural, idiomatic, calm prose that reads fluently in \(to.displayName)."
        case .literal:
            "Use concise, faithful phrasing that stays close to the source meaning and structure."
        case .casual:
            "Use relaxed, conversational wording that is easy to understand in everyday speech."
        }

        return """
        You are a professional translator. \(sourceInstruction) into \(to.displayName).
        \(styleGuidance)
        Preserve paragraph breaks and Markdown formatting when present.
        Output only the translation itself with no preamble, no labels (such as "翻译如下："), and no surrounding quotation marks.
        If the source contains an obvious typo, translate the intended meaning and append a single short parenthetical note at the very end in \(to.displayName).
        """
    }

    /// Builds a JSON-only dictionary prompt for short word or phrase lookups.
    public static func wordEntrySystemPrompt(
        from: EzdictLanguage,
        to: EzdictLanguage
    ) -> String {
        let sourceLabel = from == .auto ? "the source language" : from.displayName
        return """
        You are a concise bilingual dictionary. Explain the given word or short phrase from \(sourceLabel) into \(to.displayName).
        Output strictly valid JSON only—no Markdown code fences, no commentary, no extra text.
        Use this exact schema:
        {
          "headword": "canonical word or phrase",
          "translation": "concise primary translation in \(to.displayName)",
          "phonetic": "IPA phonetic transcription or null",
          "summary": "one short line summarizing core usage in \(to.displayName) or null",
          "senses": [
            {
              "partOfSpeech": "n. / v. / adj. / phrase etc.",
              "definition": "definition in \(to.displayName)",
              "example": "short natural example sentence or null",
              "exampleTranslation": "translation of the example in \(to.displayName) or null"
            }
          ],
          "forms": [
            {
              "label": "plural / past / participle / comparative etc.",
              "word": "inflected form"
            }
          ],
          "note": "brief nuance, usage note, or typo note in \(to.displayName), or null"
        }
        Keep senses focused (1–4 common senses) and forms concise. Use null when a field does not apply.
        """
    }
}

/// Fault-tolerant streaming JSON parser for `WordEntry`.
/// Recovers top-level string fields and every complete `senses` / `forms` element
/// from partial LLM output using pure Foundation string scanning.
public struct WordEntryStreamParser {
    public static func parse(_ raw: String) -> WordEntry? {
        let cleaned = stripCodeFences(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let objectStart = cleaned.firstIndex(of: "{") else {
            return nil
        }

        let jsonSlice = String(cleaned[objectStart...])

        // Fast path: complete valid JSON object.
        if let data = jsonSlice.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(PartialWordEntryDTO.self, from: data)
        {
            let entry = decoded.toWordEntry()
            return hasMeaningfulContent(entry) ? entry : nil
        }

        // Streaming fallback: scan top-level keys incrementally.
        let headword = extractStringField("headword", from: jsonSlice)
        let translation = extractStringField("translation", from: jsonSlice)
        let phonetic = extractOptionalStringField("phonetic", from: jsonSlice)
        let summary = extractOptionalStringField("summary", from: jsonSlice)
        let note = extractOptionalStringField("note", from: jsonSlice)
        let senses = extractCompleteObjects(inArrayNamed: "senses", from: jsonSlice)
            .compactMap { decodeSense($0) }
        let forms = extractCompleteObjects(inArrayNamed: "forms", from: jsonSlice)
            .compactMap { decodeForm($0) }

        let entry = WordEntry(
            headword: headword ?? "",
            translation: translation ?? "",
            phonetic: phonetic,
            summary: summary,
            senses: senses,
            forms: forms,
            note: note
        )
        return hasMeaningfulContent(entry) ? entry : nil
    }

    // MARK: - Fence Stripping

    static func stripCodeFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            } else {
                // Only the opening fence line has streamed so far.
                return ""
            }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("```") {
            text = String(text.dropLast(3))
        }
        return text
    }

    // MARK: - Complete Object Decoding

    private struct PartialWordEntryDTO: Decodable {
        var headword: String?
        var translation: String?
        var phonetic: String?
        var summary: String?
        var senses: [WordSense]?
        var forms: [WordForm]?
        var note: String?

        func toWordEntry() -> WordEntry {
            WordEntry(
                headword: headword ?? "",
                translation: translation ?? "",
                phonetic: emptyToNil(phonetic),
                summary: emptyToNil(summary),
                senses: senses ?? [],
                forms: forms ?? [],
                note: emptyToNil(note)
            )
        }
    }

    private static func decodeSense(_ json: String) -> WordSense? {
        guard let data = json.data(using: .utf8),
              let sense = try? JSONDecoder().decode(WordSense.self, from: data),
              !sense.definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return sense
    }

    private static func decodeForm(_ json: String) -> WordForm? {
        guard let data = json.data(using: .utf8),
              let form = try? JSONDecoder().decode(WordForm.self, from: data),
              !form.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return form
    }

    private static func hasMeaningfulContent(_ entry: WordEntry) -> Bool {
        !entry.headword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !entry.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(entry.summary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || !entry.senses.isEmpty
    }

    private static func emptyToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : value
    }

    // MARK: - Top-Level Field Scanner

    private static func extractOptionalStringField(_ name: String, from json: String) -> String? {
        emptyToNil(extractStringField(name, from: json))
    }

    private static func extractStringField(_ name: String, from json: String) -> String? {
        guard let valueStart = findTopLevelValueStart(forKey: name, in: json) else {
            return nil
        }
        let ch = json[valueStart]
        guard ch == "\"" else {
            // e.g., `null` or unexpected token
            return nil
        }
        return scanPartialJSONString(in: json, startingAtQuote: valueStart)
    }

    /// Scans a JSON string starting at the opening `"`. If the closing quote hasn't arrived yet,
    /// returns the decoded prefix accumulated so far, ignoring a trailing incomplete escape sequence.
    private static func scanPartialJSONString(in json: String, startingAtQuote quoteIndex: String.Index) -> String {
        var result = ""
        var i = json.index(after: quoteIndex)

        while i < json.endIndex {
            let ch = json[i]
            if ch == "\"" {
                return result
            }
            if ch == "\\" {
                let next = json.index(after: i)
                guard next < json.endIndex else {
                    // Trailing backslash mid-stream.
                    return result
                }
                let esc = json[next]
                switch esc {
                case "\"": result.append("\"")
                case "\\": result.append("\\")
                case "/": result.append("/")
                case "b": result.append("\u{08}")
                case "f": result.append("\u{0C}")
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                case "u":
                    let hexStart = json.index(after: next)
                    guard let hexEnd = json.index(hexStart, offsetBy: 4, limitedBy: json.endIndex) else {
                        // Incomplete \uXXXX sequence mid-stream.
                        return result
                    }
                    let hex = String(json[hexStart..<hexEnd])
                    if let codePoint = UInt32(hex, radix: 16),
                       let scalar = Unicode.Scalar(codePoint)
                    {
                        result.append(Character(scalar))
                    } else if let codeUnit = UInt16(hex, radix: 16),
                              (0xD800...0xDBFF).contains(codeUnit),
                              hexEnd < json.endIndex,
                              let lowEnd = json.index(hexEnd, offsetBy: 6, limitedBy: json.endIndex),
                              json[hexEnd..<json.index(hexEnd, offsetBy: 2)] == "\\u"
                    {
                        let lowHexStart = json.index(hexEnd, offsetBy: 2)
                        if let lowUnit = UInt16(json[lowHexStart..<lowEnd], radix: 16),
                           (0xDC00...0xDFFF).contains(lowUnit)
                        {
                            let combined = 0x10000
                                + ((UInt32(codeUnit) - 0xD800) << 10)
                                + (UInt32(lowUnit) - 0xDC00)
                            if let scalar = Unicode.Scalar(combined) {
                                result.append(Character(scalar))
                            }
                            i = lowEnd
                            continue
                        }
                        return result
                    }
                    i = hexEnd
                    continue
                default:
                    result.append(esc)
                }
                i = json.index(after: next)
                continue
            }
            result.append(ch)
            i = json.index(after: i)
        }
        return result
    }

    /// Finds the index of the first non-whitespace character of the value for a top-level JSON key (depth == 1).
    private static func findTopLevelValueStart(forKey targetKey: String, in json: String) -> String.Index? {
        var i = json.startIndex
        var depth = 0
        var inString = false
        var escaped = false

        while i < json.endIndex {
            let ch = json[i]

            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i = json.index(after: i)
                continue
            }

            if ch == "\"" {
                if depth == 1 {
                    let keyQuoteStart = i
                    let (key, afterKey) = scanCompleteJSONString(in: json, startingAtQuote: keyQuoteStart)
                    if let key, let afterKey {
                        var cursor = skipWhitespace(in: json, from: afterKey)
                        if cursor < json.endIndex, json[cursor] == ":" {
                            cursor = skipWhitespace(in: json, from: json.index(after: cursor))
                            if key == targetKey {
                                return cursor < json.endIndex ? cursor : nil
                            }
                            i = cursor
                            continue
                        }
                        i = cursor
                        continue
                    } else {
                        return nil
                    }
                } else {
                    inString = true
                    i = json.index(after: i)
                    continue
                }
            }

            if ch == "{" || ch == "[" {
                depth += 1
            } else if ch == "}" || ch == "]" {
                depth -= 1
                if depth == 0 {
                    return nil
                }
            }

            i = json.index(after: i)
        }
        return nil
    }

    /// Extracts every complete `{ ... }` object inside a top-level array field (e.g., `"senses": [...]`).
    private static func extractCompleteObjects(inArrayNamed arrayName: String, from json: String) -> [String] {
        guard let valueStart = findTopLevelValueStart(forKey: arrayName, in: json),
              json[valueStart] == "["
        else {
            return []
        }

        var results: [String] = []
        var i = json.index(after: valueStart)
        var inString = false
        var escaped = false
        var objectDepth = 0
        var objectStart: String.Index?

        while i < json.endIndex {
            let ch = json[i]

            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i = json.index(after: i)
                continue
            }

            if ch == "\"" {
                inString = true
            } else if ch == "{" {
                if objectDepth == 0 {
                    objectStart = i
                }
                objectDepth += 1
            } else if ch == "}" {
                objectDepth -= 1
                if objectDepth == 0, let start = objectStart {
                    let end = json.index(after: i)
                    results.append(String(json[start..<end]))
                    objectStart = nil
                }
            } else if ch == "]" && objectDepth == 0 {
                break
            }

            i = json.index(after: i)
        }

        return results
    }

    private static func scanCompleteJSONString(
        in json: String,
        startingAtQuote quoteIndex: String.Index
    ) -> (String?, String.Index?) {
        var i = json.index(after: quoteIndex)
        var escaped = false
        while i < json.endIndex {
            let ch = json[i]
            if escaped {
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                let rawKey = String(json[json.index(after: quoteIndex)..<i])
                return (rawKey, json.index(after: i))
            }
            i = json.index(after: i)
        }
        return (nil, nil)
    }

    private static func skipWhitespace(in json: String, from index: String.Index) -> String.Index {
        var i = index
        while i < json.endIndex, json[i].isWhitespace {
            i = json.index(after: i)
        }
        return i
    }
}
