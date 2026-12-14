import Foundation
import Security

/// The shared access group is only entitled in the two release apps. Neither the
/// widget, Share extension nor the Mac QA build can read an account's sync key.
enum SyncRelay {
    struct Link: Codable {
        let account: String?
        let key: String

        func matching(_ account: String?) -> PairingKey? {
            guard let value = PairingKey(key) else { return nil }
            // The Mac can adopt a link from its own iCloud Keychain. An iPhone
            // must match its verified Apple subject, except on the first handoff
            // from a privately provisioned Mac on that same iCloud account.
            guard let account else { return value }
            return self.account == account || (self.account == nil && value.proof == nil) ? value : nil
        }
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.aaronmakhoffman.doitdone.device-link.v2",
         kSecAttrAccessGroup as String: "KKG4DK653S.com.aaronmakhoffman.doitdone.sync",
         kSecAttrAccount as String: "Do It Done",
         kSecAttrSynchronizable as String: true,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func discover() -> Link? {
        #if DEBUG || CORE_TESTS || targetEnvironment(simulator)
        return nil
        #else
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(Link.self, from: data)
        #endif
    }

    /// Never replace a different iCloud account's credential, even on a shared Mac.
    /// Forgetting a device only affects its separate, device-local Keychain item.
    @discardableResult
    static func publish(_ value: PairingKey, account: String?) -> Bool {
        #if DEBUG || CORE_TESTS || targetEnvironment(simulator)
        return false
        #else
        guard let data = try? JSONEncoder().encode(Link(account: account, key: value.text)) else { return false }
        if let existing = discover() {
            guard existing.key == value.text else { return false }
            if existing.account != nil || account == nil { return account == nil || existing.account == account }
            return SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess
        }
        var entry = query
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
        #endif
    }
}
