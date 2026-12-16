import AppIntents
import Foundation
import WidgetKit

struct ShortcutAccountEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Account")
    static var defaultQuery = ShortcutAccountQuery()

    let id: String
    let name: String
    let accountType: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(accountType.capitalized)"
        )
    }
}

struct ShortcutAccountQuery: EntityQuery {
    func entities(for identifiers: [ShortcutAccountEntity.ID]) async throws -> [ShortcutAccountEntity] {
        let all = await loadEntities()
        return all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ShortcutAccountEntity] {
        await loadEntities()
    }

    private func loadEntities() async -> [ShortcutAccountEntity] {
        let targets = await MobileTargetsLoader.loadOrFetch()
        return Formatters.sortAccountsPrioritizingCreditCards(targets.accounts).map {
            ShortcutAccountEntity(id: $0.id, name: $0.name, accountType: $0.type)
        }
    }
}

struct ShortcutCategoryEntity: AppEntity {
    static let uncategorizedID = ""

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Category")
    static var defaultQuery = ShortcutCategoryQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ShortcutCategoryQuery: EntityQuery {
    func entities(for identifiers: [ShortcutCategoryEntity.ID]) async throws -> [ShortcutCategoryEntity] {
        let all = await loadEntities()
        return all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ShortcutCategoryEntity] {
        await loadEntities()
    }

    private func loadEntities() async -> [ShortcutCategoryEntity] {
        let targets = await MobileTargetsLoader.loadOrFetch()
        var list = [ShortcutCategoryEntity(id: ShortcutCategoryEntity.uncategorizedID, name: "Uncategorized")]
        list.append(contentsOf: targets.categories.map { ShortcutCategoryEntity(id: $0.id, name: $0.name) })
        return list
    }
}

private enum MobileTargetsLoader {
    static func loadOrFetch() async -> MobileTargetsResponse {
        let cached = WidgetDataStore.loadTargets()
        if !cached.accounts.isEmpty {
            return cached
        }
        guard let active = KeychainStore.readActiveMobileWidgetToken() else {
            return cached
        }
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        if let live = try? await APIClient.shared.fetchMobileTargets(
            mobileToken: active.token,
            mobileIdentifier: deviceID,
            isWidget: true
        ) {
            let sorted = MobileTargetsResponse(
                accounts: Formatters.sortAccountsPrioritizingCreditCards(live.accounts),
                categories: live.categories
            )
            WidgetDataStore.saveTargets(sorted)
            return sorted
        }
        return cached
    }
}

/// Logs an expense directly from a Shortcuts Home Screen widget, Siri, Control Center, or the iPhone Action Button
/// using a compact floating system prompt — without launching the Planned Wallet app.
/// Always records today's date, cleared = null, and negative expense value; requires iPhone unlock.
struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Expense"
    static var description = IntentDescription(
        "Log an expense with Amount, Merchant, Account, and Category (dated today, uncleared) without opening Planned Wallet."
    )
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Amount ($)", requestValueDialog: IntentDialog("How much was the expense?"))
    var amount: Double

    @Parameter(title: "Merchant", requestValueDialog: IntentDialog("Which merchant?"))
    var merchant: String

    @Parameter(title: "Account", requestValueDialog: IntentDialog("Which card or account?"))
    var account: ShortcutAccountEntity

    @Parameter(title: "Category", requestValueDialog: IntentDialog("Which category?"))
    var category: ShortcutCategoryEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Log $\(\.$amount) at \(\.$merchant) on \(\.$account) (\(\.$category))")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount.isFinite, amount > 0 else {
            return .result(dialog: "Amount must be greater than zero.")
        }
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else {
            return .result(dialog: "Merchant is required.")
        }
        guard let active = KeychainStore.readActiveMobileWidgetToken() else {
            throw APIError.missingMobileToken
        }

        let roundedExpense = -((abs(amount) * 100).rounded() / 100)
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        let categoryID = category.id.isEmpty ? nil : category.id

        let payload = MobileRecordCreateRequest(
            value: roundedExpense,
            dateSent: Formatters.todayISO(),
            entity: cleanMerchant,
            categoryID: categoryID
        )
        let summary = "\(Formatters.currency(roundedExpense)) at \(cleanMerchant) (\(account.name))"

        _ = await MobileSubmissionQueue.shared.flushPendingSubmissions(isWidget: true)

        do {
            _ = try await APIClient.shared.createMobileRecord(
                mobileToken: active.token,
                mobileIdentifier: deviceID,
                accountID: account.id,
                payload: payload,
                isWidget: true
            )

            WidgetDataStore.recordRecentMerchant(cleanMerchant)
            WidgetDataStore.upsertCachedVendor(
                MobileVendorSummary(entity: cleanMerchant, categoryID: categoryID),
                forAccountID: account.id
            )
            WidgetDataStore.saveLastStatus(summary)
            WidgetCenter.shared.reloadAllTimelines()

            return .result(dialog: "Logged \(summary).")
        } catch {
            if APIClient.isQueueableNetworkError(error) {
                let queued = QueuedMobileSubmission(
                    accountID: account.id,
                    accountName: account.name,
                    payload: payload
                )
                await MobileSubmissionQueue.shared.enqueue(queued)
                return .result(
                    dialog: "Queued \(summary). It will be sent automatically when network access on US networks is restored."
                )
            }
            throw error
        }
    }
}

struct PlannedWalletShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogExpenseIntent(),
            phrases: [
                "Log an expense in \(.applicationName)",
                "Add an expense in \(.applicationName)",
                "Record a purchase in \(.applicationName)",
            ],
            shortTitle: "Log Expense",
            systemImageName: "creditcard.fill"
        )
    }
}
