import Foundation

/// Lightweight key-less fallback client for Youdao dictionary lookups.
public struct YoudaoDictClient: Sendable {
    private static let defaultTimeout: TimeInterval = 5.0
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func lookup(
        _ text: String,
        from source: EzdictLanguage,
        to target: EzdictLanguage
    ) async -> TranslationResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var components = URLComponents(string: "https://dict.youdao.com/jsonapi")
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "le", value: Self.youdaoLe(source: source, target: target)),
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.defaultTimeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let start = ContinuousClock.now
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            guard let entry = Self.parseWordEntry(from: data, query: trimmed) else {
                return nil
            }
            let duration = start.duration(to: .now)
            let (seconds, attoseconds) = duration.components
            let elapsedMs = Int(seconds * 1000) + Int(attoseconds / 1_000_000_000_000_000)

            return TranslationResult(
                engine: .youdao,
                from: source,
                to: target,
                text: entry.translation,
                wordEntry: entry,
                elapsedMs: elapsedMs
            )
        } catch {
            return nil
        }
    }

    static func parseWordEntry(from data: Data, query: String) -> WordEntry? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        // English -> Chinese dictionary (`ec`)
        if let ec = root["ec"] as? [String: Any],
           let words = ec["word"] as? [[String: Any]],
           let word = words.first
        {
            let headword = (word["return-phrase"] as? [String: Any])
                .flatMap { $0["l"] as? [String: Any] }
                .flatMap { $0["i"] as? String } ?? query

            let rawPhone = (word["usphone"] as? String)
                ?? (word["ukphone"] as? String)
                ?? (word["phone"] as? String)
            let phonetic = rawPhone.flatMap { phone -> String? in
                let clean = phone.trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? nil : "/\(clean)/"
            }

            var senses: [WordSense] = []
            if let trs = word["trs"] as? [[String: Any]] {
                for item in trs {
                    guard let trArray = item["tr"] as? [[String: Any]],
                          let l = trArray.first?["l"] as? [String: Any],
                          let lines = l["i"] as? [String]
                    else { continue }
                    for line in lines {
                        let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { continue }
                        senses.append(splitPartOfSpeech(clean))
                    }
                }
            }

            var forms: [WordForm] = []
            if let wfs = word["wfs"] as? [[String: Any]] {
                for wfItem in wfs {
                    guard let wf = wfItem["wf"] as? [String: Any],
                          let name = wf["name"] as? String,
                          let value = wf["value"] as? String
                    else { continue }
                    let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let formWord = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !label.isEmpty && !formWord.isEmpty {
                        forms.append(WordForm(label: label, word: formWord))
                    }
                }
            }

            let primaryTranslation = senses.first?.definition ?? ""
            if !primaryTranslation.isEmpty || !senses.isEmpty {
                return WordEntry(
                    headword: headword,
                    translation: primaryTranslation,
                    phonetic: phonetic,
                    senses: senses,
                    forms: forms
                )
            }
        }

        // Chinese -> English dictionary (`ce`)
        if let ce = root["ce"] as? [String: Any],
           let words = ce["word"] as? [[String: Any]],
           let word = words.first,
           let trs = word["trs"] as? [[String: Any]]
        {
            var defs: [String] = []
            for item in trs {
                guard let trArray = item["tr"] as? [[String: Any]],
                      let l = trArray.first?["l"] as? [String: Any],
                      let parts = l["i"] as? [Any]
                else { continue }
                let joined = parts.compactMap { element -> String? in
                    if let text = element as? String { return text }
                    if let dict = element as? [String: Any], let text = dict["#text"] as? String {
                        return text
                    }
                    return nil
                }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty {
                    defs.append(joined)
                }
            }
            if let first = defs.first {
                let senses = defs.prefix(6).map { WordSense(partOfSpeech: "", definition: $0) }
                return WordEntry(headword: query, translation: first, senses: senses)
            }
        }

        // Machine translation fallback (`fanyi`)
        if let fanyi = root["fanyi"] as? [String: Any],
           let tran = fanyi["tran"] as? String
        {
            let clean = tran.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return WordEntry(headword: query, translation: clean)
            }
        }

        return nil
    }

    private static func splitPartOfSpeech(_ line: String) -> WordSense {
        if let dot = line.firstIndex(of: ".") {
            let prefix = String(line[..<dot]).trimmingCharacters(in: .whitespaces)
            let isPOS = !prefix.isEmpty && prefix.count <= 8 && prefix.allSatisfy { $0.isLetter || $0 == "&" || $0 == "/" }
            if isPOS {
                let after = line[line.index(after: dot)...].trimmingCharacters(in: .whitespaces)
                if !after.isEmpty {
                    return WordSense(partOfSpeech: "\(prefix).", definition: after)
                }
            }
        }
        return WordSense(partOfSpeech: "", definition: line)
    }

    private static func youdaoLe(source: EzdictLanguage, target: EzdictLanguage) -> String {
        let candidate = source == .auto ? target : source
        return candidate == .zhHans ? "eng" : candidate.youdaoCode
    }
}
