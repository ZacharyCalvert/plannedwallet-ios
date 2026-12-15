import Foundation
import Security

enum KeychainKeys {
    static let service = "com.plannedwallet.iphone.shared"
    static let mobileDeviceIdentifier = "mobile_device_identifier"
    static let mobileWidgetToken = "mobile_widget_token"
    static let mobileWidgetTokenExpiresAt = "mobile_widget_token_expires_at"
    static let mobileWidgetUsername = "mobile_widget_username"
}

/// Hardware-backed Keychain storage shared between PlannedWallet and PlannedWalletWidget
/// via `keychain-access-groups`.
///
/// Uses `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` so the 6-month mobile widget JWT and
/// device identifier are NEVER readable while the iPhone is locked and never leave this device.
enum KeychainStore {
    @discardableResult
    static func save(_ value: String, account: String) -> OSStatus {
        guard let data = value.data(using: .utf8) else { return errSecParam }
        delete(account: account)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainKeys.service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        if let accessGroup = AppConfig.keychainAccessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }

        var status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess && query[kSecAttrAccessGroup as String] != nil {
            // Fallback to default entitled access group (keychain-access-groups[0]) if explicit group fails
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemAdd(query as CFDictionary, nil)
        }
        return status
    }

    static func read(account: String) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainKeys.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let accessGroup = AppConfig.keychainAccessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }

        var result: AnyObject?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status != errSecSuccess && query[kSecAttrAccessGroup as String] != nil {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemCopyMatching(query as CFDictionary, &result)
        }
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainKeys.service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup = AppConfig.keychainAccessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
            SecItemDelete(query as CFDictionary)
            query.removeValue(forKey: kSecAttrAccessGroup as String)
        }
        SecItemDelete(query as CFDictionary)
    }

    static func getOrCreateMobileDeviceIdentifier() -> String {
        if let existing = read(account: KeychainKeys.mobileDeviceIdentifier), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        save(fresh, account: KeychainKeys.mobileDeviceIdentifier)
        return fresh
    }

    @discardableResult
    static func saveMobileWidgetToken(token: String, expiresAtISO: String, username: String) -> OSStatus {
        let tokenStatus = save(token, account: KeychainKeys.mobileWidgetToken)
        save(expiresAtISO, account: KeychainKeys.mobileWidgetTokenExpiresAt)
        save(username, account: KeychainKeys.mobileWidgetUsername)
        return tokenStatus
    }

    static func readActiveMobileWidgetToken() -> (token: String, claims: JWTClaims)? {
        guard let token = read(account: KeychainKeys.mobileWidgetToken),
              let claims = JWTClaims.decode(from: token),
              !claims.isExpired,
              claims.limitation == "mobile" else {
            return nil
        }
        return (token, claims)
    }

    static func clearMobileWidgetToken() {
        delete(account: KeychainKeys.mobileWidgetToken)
        delete(account: KeychainKeys.mobileWidgetTokenExpiresAt)
        delete(account: KeychainKeys.mobileWidgetUsername)
    }
}
