import AppIntents
import Foundation

struct WidgetAccountEntity: AppEntity, Equatable {
    static let noneID = "__none__"
    static let emptySlot = WidgetAccountEntity(id: noneID, name: "None", accountType: "")

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Account")
    static var defaultQuery = WidgetAccountQuery()

    let id: String
    let name: String
    let accountType: String

    var isNone: Bool {
        id == Self.noneID || id.isEmpty
    }

    var displayRepresentation: DisplayRepresentation {
        if isNone {
            return DisplayRepresentation(title: "None", subtitle: "Hide this slot")
        }
        return DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(accountType.capitalized)"
        )
    }

    static func cachedSortedEntities() -> [WidgetAccountEntity] {
        let cached = WidgetDataStore.loadTargets()
        return Formatters.sortAccountsPrioritizingCreditCards(cached.accounts).map {
            WidgetAccountEntity(id: $0.id, name: $0.name, accountType: $0.type)
        }
    }
}

struct WidgetAccountQuery: EntityQuery {
    func entities(for identifiers: [WidgetAccountEntity.ID]) async throws -> [WidgetAccountEntity] {
        var all = await Self.loadAllEntities()
        all.append(.emptySlot)
        return identifiers.compactMap { id in
            all.first(where: { $0.id == id })
        }
    }

    func suggestedEntities() async throws -> [WidgetAccountEntity] {
        await Self.loadAllEntities()
    }

    func defaultResult() async -> WidgetAccountEntity? {
        let all = await Self.loadAllEntities()
        return all.first ?? WidgetAccountEntity.emptySlot
    }

    static func loadAllEntities() async -> [WidgetAccountEntity] {
        let cached = WidgetAccountEntity.cachedSortedEntities()
        if !cached.isEmpty {
            return cached
        }
        guard let active = KeychainStore.readActiveMobileWidgetToken() else {
            return []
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
            return sorted.accounts.map {
                WidgetAccountEntity(id: $0.id, name: $0.name, accountType: $0.type)
            }
        }
        return []
    }
}

struct AccountSlot1OptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [WidgetAccountEntity] {
        let all = await WidgetAccountQuery.loadAllEntities()
        return all.isEmpty ? [.emptySlot] : all
    }

    func defaultResult() async -> WidgetAccountEntity? {
        let all = await WidgetAccountQuery.loadAllEntities()
        return all.indices.contains(0) ? all[0] : WidgetAccountEntity.emptySlot
    }
}

struct AccountSlot2OptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [WidgetAccountEntity] {
        var list = await WidgetAccountQuery.loadAllEntities()
        list.append(.emptySlot)
        return list
    }

    func defaultResult() async -> WidgetAccountEntity? {
        let all = await WidgetAccountQuery.loadAllEntities()
        return all.indices.contains(1) ? all[1] : WidgetAccountEntity.emptySlot
    }
}

struct AccountSlot3OptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [WidgetAccountEntity] {
        var list = await WidgetAccountQuery.loadAllEntities()
        list.append(.emptySlot)
        return list
    }

    func defaultResult() async -> WidgetAccountEntity? {
        let all = await WidgetAccountQuery.loadAllEntities()
        return all.indices.contains(2) ? all[2] : WidgetAccountEntity.emptySlot
    }
}

struct ConfigureSingleCardWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Configure Quick Expense (Single Card)"
    static var description = IntentDescription("Choose the account shown on this widget.")

    // Non-optional so Edit Widget calls AccountSlot1OptionsProvider.defaultResult() on first open.
    @Parameter(title: "Account 1", optionsProvider: AccountSlot1OptionsProvider())
    var account: WidgetAccountEntity

    init() {
        let cached = WidgetAccountEntity.cachedSortedEntities()
        self.account = cached.first ?? .emptySlot
    }
}

struct ConfigureThreeCardWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Configure Quick Expense (3 Cards)"
    static var description = IntentDescription("Choose up to 3 accounts shown on this widget.")

    // Non-optional so Edit Widget calls each slot's defaultResult() on first open
    // (showing actual account names for existing accounts and "None" if fewer than 2/3 accounts exist).
    @Parameter(title: "Account 1", optionsProvider: AccountSlot1OptionsProvider())
    var firstAccount: WidgetAccountEntity

    @Parameter(title: "Account 2", optionsProvider: AccountSlot2OptionsProvider())
    var secondAccount: WidgetAccountEntity

    @Parameter(title: "Account 3", optionsProvider: AccountSlot3OptionsProvider())
    var thirdAccount: WidgetAccountEntity

    init() {
        let cached = WidgetAccountEntity.cachedSortedEntities()
        self.firstAccount = cached.indices.contains(0) ? cached[0] : .emptySlot
        self.secondAccount = cached.indices.contains(1) ? cached[1] : .emptySlot
        self.thirdAccount = cached.indices.contains(2) ? cached[2] : .emptySlot
    }
}
