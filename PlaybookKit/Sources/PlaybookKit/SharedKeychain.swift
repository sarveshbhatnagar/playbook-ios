#if canImport(Security)
import Foundation
import Security

/// The sign-in token, stored in a Keychain access group the app and its
/// widget share, so the widget's log buttons can save. Falls back to the
/// app's private Keychain when the group isn't available (an unsigned
/// simulator build), in which case the widget saves through the app instead.
public enum SharedKeychain {
    static let service = "ai.revalent.playbook"

    /// `$(AppIdentifierPrefix)$(APP_BUNDLE_ID)`, from the `KeychainGroup` Info.plist key.
    public static var group: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String,
              !g.isEmpty, !g.hasPrefix("$(") else { return nil }
        return g
    }

    private static func query(_ account: String, group: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    public static func read(_ account: String) -> String? {
        for g in [group, nil] {
            var q = query(account, group: g)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
               let d = out as? Data, let s = String(data: d, encoding: .utf8) { return s }
            if group == nil { break }
        }
        return nil
    }

    public static func write(_ account: String, _ value: String) {
        delete(account)
        for g in [group, nil] {
            var q = query(account, group: g)
            q[kSecValueData as String] = Data(value.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { return }
            if group == nil { return }
        }
    }

    public static func delete(_ account: String) {
        SecItemDelete(query(account, group: nil) as CFDictionary)
        if let group { SecItemDelete(query(account, group: group) as CFDictionary) }
    }

    /// Move a token saved before the widget existed into the shared group.
    public static func migrate(_ account: String) {
        guard let group else { return }
        var q = query(account, group: group)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess { return }
        if let v = read(account) { write(account, v) }
    }
}
#endif
