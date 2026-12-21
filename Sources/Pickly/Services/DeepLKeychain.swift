import Foundation
import Security

struct DeepLKeychain {
    let service: String
    init(service: String = "com.kingabird.PopBar.DeepL") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: "api-key"]
    }

    enum Failure: LocalizedError {
        case access, invalid
        var errorDescription: String? {
            switch self {
            case .access: "无法访问钥匙串，请检查钥匙串是否已解锁。"
            case .invalid: "请输入有效的 DeepL API 密钥。"
            }
        }
    }

    func hasKey() throws -> Bool {
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw Failure.access }
        return true
    }

    func configuration() throws -> DeepLConfiguration {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { throw DeepLTranslationError.missingAPIKey }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8),
              let config = DeepLConfiguration.make(apiKey: key) else { throw Failure.access }
        return config
    }

    func save(_ key: String) throws {
        guard let config = DeepLConfiguration.make(apiKey: key) else { throw Failure.invalid }
        let data = Data(config.apiKey.utf8)
        let value = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.access }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.access }
    }
}
