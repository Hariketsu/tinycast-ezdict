import Foundation
import Security

/// Persists non-secret extension configuration in `<dataFolder>/config.json`
/// and manages per-provider API keys in the macOS Keychain.
public actor ConfigStore {
    public static let keychainService = "com.hariketsu.tinycast-ezdict.provider-keys"

    public let dataFolder: URL
    public let configURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(dataFolder: URL) {
        self.dataFolder = dataFolder
        self.configURL = dataFolder.appendingPathComponent("config.json", isDirectory: false)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()
    }

    public func load() -> EzdictConfig {
        guard let data = try? Data(contentsOf: configURL),
              let config = try? decoder.decode(EzdictConfig.self, from: data)
        else {
            return EzdictConfig()
        }
        return config
    }

    public func save(_ config: EzdictConfig) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dataFolder.path) {
            try fm.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        }
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: [.atomic])
    }

    @discardableResult
    public func update(_ transform: @Sendable (inout EzdictConfig) -> Void) throws -> EzdictConfig {
        var config = load()
        transform(&config)
        try save(config)
        return config
    }

    // MARK: - Host Preference Merging

    public static func mergingHostPreferences(
        into config: EzdictConfig,
        defaultTargetLanguage: String? = nil,
        secondLanguage: String? = nil,
        enableAppleTranslate: Bool? = nil
    ) -> EzdictConfig {
        var merged = config
        if let raw = defaultTargetLanguage,
           let lang = EzdictLanguage(rawValue: raw),
           lang != .auto
        {
            merged.primaryTarget = lang
        }
        if let raw = secondLanguage,
           let lang = EzdictLanguage(rawValue: raw),
           lang != .auto
        {
            merged.secondTarget = lang
        }
        if let enableAppleTranslate {
            merged.enableAppleTranslate = enableAppleTranslate
        }
        return merged
    }

    public static func mergingHostPreferences(
        into config: EzdictConfig,
        preferences: [String: String]
    ) -> EzdictConfig {
        let appleFlag: Bool?
        if let raw = preferences["enable-apple-translate"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch raw {
            case "true", "1", "yes": appleFlag = true
            case "false", "0", "no": appleFlag = false
            default: appleFlag = nil
            }
        } else {
            appleFlag = nil
        }
        return mergingHostPreferences(
            into: config,
            defaultTargetLanguage: preferences["default-target-language"],
            secondLanguage: preferences["second-language"],
            enableAppleTranslate: appleFlag
        )
    }

    // MARK: - API Key Resolution & Keychain Storage

    /// Resolves the active API key. Tinycast's `llm-api-key` secret preference overrides
    /// the per-provider Keychain entry when non-empty.
    public static func resolveAPIKey(hostSecret: String?, config: EzdictConfig) -> String? {
        if let secret = hostSecret?.trimmingCharacters(in: .whitespacesAndNewlines), !secret.isEmpty {
            return secret
        }
        return readAPIKey(for: config.provider)
    }

    public static func readAPIKey(for provider: ProviderID) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    public static func writeAPIKey(_ apiKey: String?, for provider: ProviderID) -> Bool {
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return deleteAPIKey(for: provider)
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: provider.rawValue,
        ]
        guard let data = trimmed.data(using: .utf8) else { return false }

        let updateAttrs: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    @discardableResult
    public static func deleteAPIKey(for provider: ProviderID) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: provider.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
