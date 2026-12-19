import EzdictCore
import Foundation
import Testing
import TinycastProtocol

private let repoRootURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // EzdictCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // repo root

private func loadManifestData() throws -> Data {
    let url = repoRootURL.appendingPathComponent("extension/extension.json")
    return try Data(contentsOf: url)
}

@Suite("Manifest and Protocol")
struct ManifestAndProtocolTests {
    @Test("Authored extension.json passes validation with nil api and id ezdict")
    func authoredManifestValidates() throws {
        let data = try loadManifestData()
        let manifest = try ExtensionManifest.validated(from: data)

        #expect(manifest.id == "ezdict")
        #expect(manifest.name == "Ezdict")
        #expect(manifest.api == nil)
        #expect(manifest.icon == "assets/icon.png")
        #expect(!manifest.commands.isEmpty)
    }

    @Test("Stamping api 1.0 decodes with ExtensionAPIVersion.current and is rejected by authored validator")
    func stampedManifestDecodesCurrentAPI() throws {
        let data = try loadManifestData()
        var jsonObject = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        jsonObject["api"] = "1.0"
        let stampedData = try JSONSerialization.data(withJSONObject: jsonObject)

        let decoded = try JSONDecoder().decode(ExtensionManifest.self, from: stampedData)
        #expect(decoded.api == ExtensionAPIVersion.current)
        #expect(ExtensionAPIVersion.current.canRun(try #require(decoded.api)))

        do {
            _ = try ExtensionManifest.validated(from: stampedData)
            Issue.record("Expected ExtensionManifest.validated(from:) to reject stamped api field")
        } catch let error as ExtensionManifest.ValidationError {
            #expect(error.issues == [.stampedAPI])
        }
    }

    @Test("PipeFraming.encode writes exact 4-byte little-endian length prefix")
    func pipeFramingEncodeLittleEndianLengthPrefix() throws {
        let message = ExtensionWire.ToExtension.event(
            .init(revision: 3, input: .search(text: "你好 world", filterID: "all"))
        )
        let frame = try PipeFraming.encode(message, maximum: ExtensionWire.maximumFrameBytes)

        #expect(frame.payload.count == Int(UInt32(littleEndian: frame.length)))

        let pipe = Pipe()
        try PipeFraming.write(message, to: pipe.fileHandleForWriting, maximum: ExtensionWire.maximumFrameBytes)
        try pipe.fileHandleForWriting.close()

        let raw = try #require(try pipe.fileHandleForReading.readToEnd())
        #expect(raw.count == 4 + frame.payload.count)

        let headerBytes = Array(raw.prefix(4))
        let expectedCount = frame.payload.count
        #expect(headerBytes[0] == UInt8(expectedCount & 0xFF))
        #expect(headerBytes[1] == UInt8((expectedCount >> 8) & 0xFF))
        #expect(headerBytes[2] == UInt8((expectedCount >> 16) & 0xFF))
        #expect(headerBytes[3] == UInt8((expectedCount >> 24) & 0xFF))
        #expect(try JSONDecoder().decode(ExtensionWire.ToExtension.self, from: Data(raw.dropFirst(4))) == message)
        #expect(try JSONDecoder().decode(ExtensionWire.ToExtension.self, from: frame.payload) == message)
    }

    @Test("PipeFraming round-trips ToExtension and ToMainApp over Pipe")
    func pipeFramingRoundTrip() throws {
        let screenToken = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let toExtensionMessages: [ExtensionWire.ToExtension] = [
            .start(
                .init(
                    api: .current,
                    command: EzdictCommandID.translate,
                    reason: .user,
                    preferences: [
                        "default-target-language": .text("zh-Hans"),
                        "enable-apple-translate": .bool(true),
                    ],
                    dataFolder: URL(fileURLWithPath: "/tmp/ezdict-data"),
                    locale: "zh-CN",
                    appearance: .dark,
                    arguments: ["query": "serendipity"]
                )
            ),
            .event(.init(revision: 2, input: .action(EzdictActionID.copyTranslation), screenToken: screenToken)),
            .screen(.init(id: "settings", token: screenToken)),
            .stop(.init(reason: .closed)),
        ]

        let extPipe = Pipe()
        for msg in toExtensionMessages {
            try PipeFraming.write(msg, to: extPipe.fileHandleForWriting, maximum: ExtensionWire.maximumFrameBytes)
        }
        try extPipe.fileHandleForWriting.close()

        var decodedExt: [ExtensionWire.ToExtension] = []
        while let msg = try PipeFraming.read(
            ExtensionWire.ToExtension.self,
            from: extPipe.fileHandleForReading,
            maximum: ExtensionWire.maximumFrameBytes
        ) {
            decodedExt.append(msg)
        }
        #expect(decodedExt == toExtensionMessages)

        let toMainMessages: [ExtensionWire.ToMainApp] = [
            .render(
                .init(
                    revision: 1,
                    ui: .detail(
                        .init(
                            markdown: "偶然发现珍贵事物的运气",
                            isLoading: false,
                            actions: [],
                            metadata: [.text(label: "词典", value: "AI")]
                        )
                    ),
                    screenToken: screenToken
                )
            ),
            .actionFailure(screenToken: screenToken),
            .finish(.init(hud: "已复制")),
        ]

        let mainPipe = Pipe()
        for msg in toMainMessages {
            try PipeFraming.write(msg, to: mainPipe.fileHandleForWriting, maximum: ExtensionWire.maximumFrameBytes)
        }
        try mainPipe.fileHandleForWriting.close()

        var decodedMain: [ExtensionWire.ToMainApp] = []
        while let msg = try PipeFraming.read(
            ExtensionWire.ToMainApp.self,
            from: mainPipe.fileHandleForReading,
            maximum: ExtensionWire.maximumFrameBytes
        ) {
            decodedMain.append(msg)
        }
        #expect(decodedMain == toMainMessages)
    }

    @Test("PipeFraming rejects payloads larger than maximum and invalid header lengths")
    func pipeFramingRejectsOversizedPayload() throws {
        let bigText = String(repeating: "a", count: 256)
        let message = ExtensionWire.ToExtension.event(.init(revision: 1, input: .search(text: bigText)))

        do {
            _ = try PipeFraming.encode(message, maximum: 64)
            Issue.record("Expected PipeFraming.encode to reject payload exceeding maximum")
        } catch let error as CocoaError {
            #expect(error.code == .coderInvalidValue)
        }

        let pipe = Pipe()
        var oversizedLength = UInt32(65).littleEndian
        try withUnsafeBytes(of: &oversizedLength) { bytes in
            try pipe.fileHandleForWriting.write(contentsOf: bytes)
        }
        try pipe.fileHandleForWriting.close()

        do {
            _ = try PipeFraming.read(
                ExtensionWire.ToExtension.self,
                from: pipe.fileHandleForReading,
                maximum: 64
            )
            Issue.record("Expected PipeFraming.read to reject frame header exceeding maximum")
        } catch let error as CocoaError {
            #expect(error.code == .coderReadCorrupt)
        }

        let zeroPipe = Pipe()
        var zeroLength = UInt32(0).littleEndian
        try withUnsafeBytes(of: &zeroLength) { bytes in
            try zeroPipe.fileHandleForWriting.write(contentsOf: bytes)
        }
        try zeroPipe.fileHandleForWriting.close()

        do {
            _ = try PipeFraming.read(
                ExtensionWire.ToExtension.self,
                from: zeroPipe.fileHandleForReading,
                maximum: 64
            )
            Issue.record("Expected PipeFraming.read to reject zero-length frame header")
        } catch let error as CocoaError {
            #expect(error.code == .coderReadCorrupt)
        }
    }

    @Test("EzdictLanguage codes map accurately for BCP-47, Youdao, and Bing")
    func languageCodes() {
        let expected: [(EzdictLanguage, bcp47: String, youdao: String, bing: String)] = [
            (.auto, "en", "auto", "auto-detect"),
            (.zhHans, "zh-CN", "zh-CHS", "zh-Hans"),
            (.en, "en-US", "en", "en"),
            (.ja, "ja-JP", "ja", "ja"),
            (.ko, "ko-KR", "ko", "ko"),
            (.fr, "fr-FR", "fr", "fr"),
            (.de, "de-DE", "de", "de"),
            (.es, "es-ES", "es", "es"),
        ]

        #expect(expected.count == EzdictLanguage.allCases.count)
        for entry in expected {
            #expect(entry.0.bcp47 == entry.bcp47)
            #expect(entry.0.youdaoCode == entry.youdao)
            #expect(entry.0.bingCode == entry.bing)
        }
    }

    @Test("ProviderID default endpoints and models match specification")
    func providerDefaults() {
        #expect(ProviderID.deepseek.defaultBaseURL == "https://api.deepseek.com")
        #expect(ProviderID.deepseek.defaultModel == "deepseek-flash")

        #expect(ProviderID.localProxy.rawValue == "local-proxy")
        #expect(ProviderID.localProxy.defaultBaseURL == "http://127.0.0.1:3425")
        #expect(ProviderID.localProxy.defaultModel == "deepseek-flash")

        #expect(ProviderID.openrouter.defaultBaseURL == "https://openrouter.ai/api/v1")
        #expect(ProviderID.openrouter.defaultModel == "google/gemini-2.5-flash")

        #expect(ProviderID.ollama.defaultBaseURL == "http://127.0.0.1:11434/v1")
        #expect(ProviderID.ollama.defaultModel == "qwen2.5:14b")

        #expect(ProviderID.custom.defaultBaseURL == "")
        #expect(ProviderID.custom.defaultModel == "")
    }

    @Test("EzdictConfig defaults and Codable round-trip")
    func configCodableRoundTrip() throws {
        let defaultConfig = EzdictConfig()
        #expect(defaultConfig.provider == .deepseek)
        #expect(defaultConfig.baseURL == ProviderID.deepseek.defaultBaseURL)
        #expect(defaultConfig.model == ProviderID.deepseek.defaultModel)
        #expect(defaultConfig.thinking == .off)
        #expect(defaultConfig.primaryTarget == .zhHans)
        #expect(defaultConfig.secondTarget == .en)
        #expect(defaultConfig.showWordDictionary)
        #expect(defaultConfig.streamOutput)
        #expect(!defaultConfig.autoSpeakWord)
        #expect(defaultConfig.enableAppleTranslate)
        #expect(defaultConfig.enableYoudaoDict)
        #expect(defaultConfig.enableBingTranslate)
        #expect(defaultConfig.defaultStyle == .natural)
        #expect(defaultConfig.maxTokens == nil)

        let customConfig = EzdictConfig(
            provider: .openrouter,
            baseURL: "https://openrouter.ai/api/v1",
            model: "google/gemini-2.5-flash",
            thinking: .medium,
            primaryTarget: .ja,
            secondTarget: .zhHans,
            showWordDictionary: false,
            streamOutput: false,
            autoSpeakWord: true,
            enableAppleTranslate: false,
            enableYoudaoDict: true,
            enableBingTranslate: false,
            defaultStyle: .casual,
            maxTokens: 2048
        )

        let data = try JSONEncoder().encode(customConfig)
        let decoded = try JSONDecoder().decode(EzdictConfig.self, from: data)
        #expect(decoded == customConfig)
    }
}
