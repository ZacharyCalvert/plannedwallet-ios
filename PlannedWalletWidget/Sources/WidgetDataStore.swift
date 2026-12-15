import Foundation

/// Non-sensitive shared cache between PlannedWallet and PlannedWalletWidget via App Group.
/// Never stores passwords, balances, transaction history, or authentication tokens.
enum WidgetDataStore {
    private static let targetsKey = "pw_mobile_widget_targets"
    private static let targetsSyncedAtKey = "pw_mobile_widget_targets_synced_at"
    private static let lastStatusKey = "pw_mobile_widget_last_status"
    private static let recentMerchantsKey = "pw_mobile_recent_merchants"
    private static let maxRecentMerchants = 12

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppConfig.appGroupID) ?? .standard
    }

    static func saveTargets(_ targets: MobileTargetsResponse) {
        guard let data = try? JSONEncoder().encode(targets) else { return }
        defaults?.set(data, forKey: targetsKey)
        defaults?.set(Date().timeIntervalSince1970, forKey: targetsSyncedAtKey)
    }

    static func shouldRefreshTargets(minInterval: TimeInterval = 3600) -> Bool {
        if loadTargets().accounts.isEmpty {
            return true
        }
        let lastSync = defaults?.double(forKey: targetsSyncedAtKey) ?? 0
        guard lastSync > 0 else { return true }
        return Date().timeIntervalSince1970 - lastSync >= minInterval
    }

    static func loadTargets() -> MobileTargetsResponse {
        guard let data = defaults?.data(forKey: targetsKey),
              let decoded = try? JSONDecoder().decode(MobileTargetsResponse.self, from: data) else {
            return MobileTargetsResponse(accounts: [], categories: [])
        }
        return decoded
    }

    static func saveLastStatus(_ status: String) {
        defaults?.set(status, forKey: lastStatusKey)
    }

    static func loadLastStatus() -> String? {
        defaults?.string(forKey: lastStatusKey)
    }

    static func recordRecentMerchant(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = loadRecentMerchants().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        if list.count > maxRecentMerchants {
            list = Array(list.prefix(maxRecentMerchants))
        }
        defaults?.set(list, forKey: recentMerchantsKey)
    }

    static func loadRecentMerchants() -> [String] {
        defaults?.stringArray(forKey: recentMerchantsKey) ?? []
    }

    static func clearAll() {
        defaults?.removeObject(forKey: targetsKey)
        defaults?.removeObject(forKey: targetsSyncedAtKey)
        defaults?.removeObject(forKey: lastStatusKey)
        defaults?.removeObject(forKey: recentMerchantsKey)
    }
}
