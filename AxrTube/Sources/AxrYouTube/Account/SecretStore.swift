import Foundation
import Security

/// Хранилище секретов. В приложении это Keychain, в тестах — словарь.
package struct SecretStore: Sendable {
    package let read: @Sendable (_ service: String, _ key: String) -> String?
    /// `nil` вместо значения удаляет запись.
    package let write: @Sendable (_ service: String, _ key: String, _ value: String?) throws -> Void

    package init(
        read: @escaping @Sendable (String, String) -> String?,
        write: @escaping @Sendable (String, String, String?) throws -> Void
    ) {
        (self.read, self.write) = (read, write)
    }

    package struct Failure: LocalizedError {
        let status: OSStatus
        package var errorDescription: String? { "Keychain не принял запись (код \(status))" }
    }

    package static let keychain = SecretStore(
        read: { service, key in
            var query = item(service, key)
            query[kSecReturnData] = true
            var found: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
            return (found as? Data).flatMap { String(data: $0, encoding: .utf8) }
        },
        write: { service, key, value in
            let query = item(service, key)
            guard let value else {
                let status = SecItemDelete(query as CFDictionary)
                return try check(status == errSecItemNotFound ? errSecSuccess : status)
            }
            // После первой разблокировки: иначе вход пропадал бы при работе в фоне.
            let content: [CFString: Any] = [
                kSecValueData: Data(value.utf8),
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
            ]
            // Обновление на месте: при сбое прежнее значение останется целым.
            let status = SecItemUpdate(query as CFDictionary, content as CFDictionary)
            guard status == errSecItemNotFound else { return try check(status) }
            try check(SecItemAdd(query.merging(content) { $1 } as CFDictionary, nil))
        }
    )

    private static func item(_ service: String, _ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    private static func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw Failure(status: status) }
    }
}
