import Foundation
import Security

nonisolated enum PgyerKeychain {
    private static let service = "com.zhihua.devkit.pgyer"
    private static let account = "api-key"

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func load() throws -> String {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)

        guard status == errSecSuccess else { throw CredentialError.keychain(status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw CredentialError.invalidKey
        }
        return key
    }

    static func save(_ key: String) throws {
        let data = try keyData(key)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw CredentialError.keychain(status) }

        var item = query
        item[kSecValueData as String] = data
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw CredentialError.keychain(added) }
    }

    static func pipe(for key: String) throws -> Pipe {
        var input = try keyData(key)
        input.append(0x0A)
        // 凭据小于管道缓冲容量，可以在子进程启动前写入。
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: input)
        try pipe.fileHandleForWriting.close()
        return pipe
    }

    private static func keyData(_ key: String) throws -> Data {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count < 512,
              value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw CredentialError.invalidKey
        }
        return Data(value.utf8)
    }
}

private nonisolated enum CredentialError: LocalizedError {
    case invalidKey
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidKey:
            "请输入有效的蒲公英 API Key"
        case .keychain(errSecItemNotFound):
            "钥匙串中没有已保存的蒲公英 API Key，请手动输入"
        case .keychain(errSecUserCanceled):
            "已取消钥匙串访问"
        case .keychain:
            "无法访问 DevKit 的蒲公英钥匙串项目"
        }
    }
}
