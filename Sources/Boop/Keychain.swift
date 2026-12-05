import Foundation
import Security
import LocalAuthentication

enum Keychain {
    static let service = "com.sharad.boop"
    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: id]
    }
    static func set(_ password: String, for id: String) throws {
        let data = Data(password.utf8)
        let status = SecItemUpdate(query(id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(id)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(q as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw keychainError(addStatus) }
        } else if status != errSecSuccess {
            throw keychainError(status)
        }
    }
    private static func keychainError(_ status: OSStatus) -> MailError {
        let description = SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status)"
        return MailError("Could not access Keychain: \(description)")
    }
    static func get(_ id: String) -> String? {
        try? read(id)
    }
    /// A missing item is different from a locked or denied Keychain.
    static func read(_ id: String) throws -> String? {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let d = out as? Data else { throw keychainError(status) }
        guard let value = String(data: d, encoding: .utf8) else { throw MailError("Keychain item has invalid data.") }
        return value
    }
    /// UI discovery must never prompt merely to decide whether to show a provider.
    static func exists(_ id: String) -> Bool {
        var q = query(id)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = LAContext()
        context.interactionNotAllowed = true
        q[kSecUseAuthenticationContext as String] = context
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }
    static func delete(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
}
