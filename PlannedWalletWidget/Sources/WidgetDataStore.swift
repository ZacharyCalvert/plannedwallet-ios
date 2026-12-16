import Foundation

/// Shared cache between PlannedWallet and PlannedWalletWidget via App Group.
/// Stores account/category targets, cached per-account vendor autocomplete lists, and offline queued quick-add submissions.
/// Never stores passwords, balances, or authentication tokens.
enum WidgetDataStore {
    private static let targetsKey = "pw_mobile_widget_targets"
    private static let targetsSyncedAtKey = "pw_mobile_widget_targets_synced_at"
    private static let lastStatusKey = "pw_mobile_widget_last_status"
    private static let recentMerchantsKey = "pw_mobile_recent_merchants"
    private static let accountVendorsKey = "pw_mobile_account_vendors_v1"
    private static let pendingSubmissionsKey = "pw_mobile_pending_submissions_v1"
    private static let maxRecentMerchants = 12
    private static let maxPendingSubmissions = 200

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppConfig.appGroupID) ?? .standard
    }

    private static func store(_ override: UserDefaults?) -> UserDefaults? {
        override ?? defaults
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

    // MARK: - Per-Account Vendor Autocomplete Cache

    static func saveVendors(
        _ vendors: [MobileVendorSummary],
        forAccountID accountID: String,
        in userDefaults: UserDefaults? = nil
    ) {
        guard !accountID.isEmpty else { return }
        var map = loadAllVendorsMap(in: userDefaults)
        map[accountID] = vendors
        guard let data = try? JSONEncoder().encode(map) else { return }
        store(userDefaults)?.set(data, forKey: accountVendorsKey)
    }

    static func loadVendors(
        forAccountID accountID: String,
        in userDefaults: UserDefaults? = nil
    ) -> [MobileVendorSummary] {
        guard !accountID.isEmpty else { return [] }
        return loadAllVendorsMap(in: userDefaults)[accountID] ?? []
    }

    /// Promotes or inserts a merchant + latest category at the front of the account's cached vendor list.
    static func upsertCachedVendor(
        _ vendor: MobileVendorSummary,
        forAccountID accountID: String,
        in userDefaults: UserDefaults? = nil
    ) {
        let cleanEntity = vendor.entity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !accountID.isEmpty, !cleanEntity.isEmpty else { return }
        var list = loadVendors(forAccountID: accountID, in: userDefaults)
            .filter { $0.entity.caseInsensitiveCompare(cleanEntity) != .orderedSame }
        list.insert(MobileVendorSummary(entity: cleanEntity, categoryID: vendor.categoryID), at: 0)
        saveVendors(list, forAccountID: accountID, in: userDefaults)
    }

    private static func loadAllVendorsMap(in userDefaults: UserDefaults?) -> [String: [MobileVendorSummary]] {
        guard let data = store(userDefaults)?.data(forKey: accountVendorsKey),
              let decoded = try? JSONDecoder().decode([String: [MobileVendorSummary]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    // MARK: - Offline Pending Quick-Add Submission Queue

    static func loadPendingSubmissions(in userDefaults: UserDefaults? = nil) -> [QueuedMobileSubmission] {
        guard let data = store(userDefaults)?.data(forKey: pendingSubmissionsKey),
              let decoded = try? JSONDecoder().decode([QueuedMobileSubmission].self, from: data) else {
            return []
        }
        return decoded
    }

    static func savePendingSubmissions(
        _ submissions: [QueuedMobileSubmission],
        in userDefaults: UserDefaults? = nil
    ) {
        let trimmed = submissions.count > maxPendingSubmissions
            ? Array(submissions.suffix(maxPendingSubmissions))
            : submissions
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        store(userDefaults)?.set(data, forKey: pendingSubmissionsKey)
    }

    static func enqueuePendingSubmission(
        _ submission: QueuedMobileSubmission,
        in userDefaults: UserDefaults? = nil
    ) {
        var list = loadPendingSubmissions(in: userDefaults)
        guard !list.contains(where: { $0.id == submission.id }) else { return }
        list.append(submission)
        savePendingSubmissions(list, in: userDefaults)
    }

    static func removePendingSubmission(id: String, in userDefaults: UserDefaults? = nil) {
        let updated = loadPendingSubmissions(in: userDefaults).filter { $0.id != id }
        savePendingSubmissions(updated, in: userDefaults)
    }

    static func clearAll(in userDefaults: UserDefaults? = nil) {
        let target = store(userDefaults)
        target?.removeObject(forKey: targetsKey)
        target?.removeObject(forKey: targetsSyncedAtKey)
        target?.removeObject(forKey: lastStatusKey)
        target?.removeObject(forKey: recentMerchantsKey)
        target?.removeObject(forKey: accountVendorsKey)
        target?.removeObject(forKey: pendingSubmissionsKey)
    }
}
