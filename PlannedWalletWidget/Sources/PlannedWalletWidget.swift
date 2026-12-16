import AppIntents
import SwiftUI
import WidgetKit

struct QuickExpenseEntry: TimelineEntry {
    let date: Date
    let isEnrolled: Bool
    let preferredAccount: MobileAccountSummary?
    let accounts: [MobileAccountSummary]
    let lastStatus: String?
}

private enum WidgetEntryFactory {
    static func placeholder(slotCount: Int) -> QuickExpenseEntry {
        let samples = [
            MobileAccountSummary(id: "sample-1", name: "Everyday Credit Card", type: "credit card"),
            MobileAccountSummary(id: "sample-2", name: "Travel Credit Card", type: "credit card"),
            MobileAccountSummary(id: "sample-3", name: "Primary Checking", type: "checking"),
        ]
        let slice = Array(samples.prefix(slotCount))
        return QuickExpenseEntry(
            date: Date(),
            isEnrolled: true,
            preferredAccount: slice.first,
            accounts: slice,
            lastStatus: "-$42.50 at Fuel Station"
        )
    }

    /// Opportunistically refreshes account/category targets at most once per hour when the iPhone is unlocked,
    /// so Edit Widget saves redraw immediately from local cache without blocking on a network call.
    static func refreshCachedTargetsIfNeeded() async {
        guard WidgetDataStore.shouldRefreshTargets(minInterval: 3600),
              let active = KeychainStore.readActiveMobileWidgetToken() else {
            return
        }
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        guard let fetched = try? await APIClient.shared.fetchMobileTargets(
            mobileToken: active.token,
            mobileIdentifier: deviceID,
            isWidget: true
        ) else {
            return
        }
        let sorted = MobileTargetsResponse(
            accounts: Formatters.sortAccountsPrioritizingCreditCards(fetched.accounts),
            categories: fetched.categories
        )
        WidgetDataStore.saveTargets(sorted)
    }

    /// Flushes any offline-queued Quick Add submissions whenever the widget wakes while the iPhone is unlocked.
    static func flushPendingSubmissionsIfNeeded() async {
        _ = await MobileSubmissionQueue.shared.flushPendingSubmissions(isWidget: true)
    }

    static func makeEntry(choices: [WidgetSlotChoice]) -> QuickExpenseEntry {
        let cached = WidgetDataStore.loadTargets()
        let ordered = Formatters.resolveAccountSlots(cached.accounts, choices: choices)
        let isEnrolled = KeychainStore.readActiveMobileWidgetToken() != nil || !cached.accounts.isEmpty

        return QuickExpenseEntry(
            date: Date(),
            isEnrolled: isEnrolled,
            preferredAccount: ordered.first,
            accounts: ordered,
            lastStatus: WidgetDataStore.loadLastStatus()
        )
    }

    static func slotChoice(for parameter: IntentParameter<WidgetAccountEntity>) -> WidgetSlotChoice {
        if #available(iOS 18.2, *) {
            switch parameter.valueState {
            case .unset:
                return .autoFill
            case .set(let entity):
                return entity.isNone ? .none : .account(entity.id)
            @unknown default:
                return .autoFill
            }
        }
        let entity = parameter.wrappedValue
        return entity.isNone ? .none : .account(entity.id)
    }
}

struct SingleCardExpenseProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuickExpenseEntry {
        WidgetEntryFactory.placeholder(slotCount: 1)
    }

    func snapshot(for configuration: ConfigureSingleCardWidgetIntent, in context: Context) async -> QuickExpenseEntry {
        let choice = WidgetEntryFactory.slotChoice(for: configuration.$account)
        return WidgetEntryFactory.makeEntry(choices: [choice])
    }

    func timeline(for configuration: ConfigureSingleCardWidgetIntent, in context: Context) async -> Timeline<QuickExpenseEntry> {
        await WidgetEntryFactory.flushPendingSubmissionsIfNeeded()
        await WidgetEntryFactory.refreshCachedTargetsIfNeeded()
        let choice = WidgetEntryFactory.slotChoice(for: configuration.$account)
        let entry = WidgetEntryFactory.makeEntry(choices: [choice])
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 4, to: Date()) ?? Date().addingTimeInterval(14400)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

struct ThreeCardExpenseProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuickExpenseEntry {
        WidgetEntryFactory.placeholder(slotCount: 3)
    }

    func snapshot(for configuration: ConfigureThreeCardWidgetIntent, in context: Context) async -> QuickExpenseEntry {
        let choices = [
            WidgetEntryFactory.slotChoice(for: configuration.$firstAccount),
            WidgetEntryFactory.slotChoice(for: configuration.$secondAccount),
            WidgetEntryFactory.slotChoice(for: configuration.$thirdAccount),
        ]
        return WidgetEntryFactory.makeEntry(choices: choices)
    }

    func timeline(for configuration: ConfigureThreeCardWidgetIntent, in context: Context) async -> Timeline<QuickExpenseEntry> {
        await WidgetEntryFactory.flushPendingSubmissionsIfNeeded()
        await WidgetEntryFactory.refreshCachedTargetsIfNeeded()
        let choices = [
            WidgetEntryFactory.slotChoice(for: configuration.$firstAccount),
            WidgetEntryFactory.slotChoice(for: configuration.$secondAccount),
            WidgetEntryFactory.slotChoice(for: configuration.$thirdAccount),
        ]
        let entry = WidgetEntryFactory.makeEntry(choices: choices)
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 4, to: Date()) ?? Date().addingTimeInterval(14400)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}

struct QuickExpenseWidgetView: View {
    private static let brandBlue = Color(red: 0.145, green: 0.388, blue: 0.922)

    @Environment(\.widgetFamily) private var family
    let entry: QuickExpenseEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "creditcard.fill")
                    .font(.title3)
            }
            .widgetURL(AppConfig.quickAddDeepLink(accountID: entry.preferredAccount?.id))

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Planned Wallet", systemImage: "creditcard.fill")
                    .font(.caption.bold())
                Text(entry.preferredAccount?.name ?? (entry.isEnrolled ? "Add Expense" : "Sign in to link"))
                    .font(.caption2)
                    .lineLimit(1)
                    .privacySensitive()
                if let last = entry.lastStatus {
                    Text(last)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive()
                }
            }
            .widgetURL(AppConfig.quickAddDeepLink(accountID: entry.preferredAccount?.id))

        case .systemMedium:
            mediumWidgetView

        default:
            smallWidgetView
        }
    }

    private var smallWidgetView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "creditcard.and.123")
                    .font(.title3)
                    .foregroundStyle(Self.brandBlue)
                Spacer()
                Circle()
                    .fill(entry.isEnrolled ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
            }

            Spacer()

            Text("Add Expense")
                .font(.headline)

            Text(entry.preferredAccount?.name ?? (entry.isEnrolled ? "Tap to add spend" : "Open app to sign in"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .privacySensitive()

            if let last = entry.lastStatus {
                Text(last)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .privacySensitive()
            }
        }
        .widgetURL(AppConfig.quickAddDeepLink(accountID: entry.preferredAccount?.id))
    }

    private var mediumWidgetView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Planned Wallet", systemImage: "creditcard.fill")
                    .font(.caption.bold())
                    .foregroundStyle(Self.brandBlue)
                Spacer()
                if !entry.isEnrolled {
                    Text("Sign in required")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if entry.accounts.isEmpty {
                Link(destination: AppConfig.quickAddDeepLink(accountID: nil)) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text(entry.isEnrolled ? "Tap to add an expense" : "Open Planned Wallet to link this iPhone")
                            .font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(entry.accounts) { acc in
                        Link(destination: AppConfig.quickAddDeepLink(accountID: acc.id)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(acc.type.capitalized)
                                    .font(.caption2.bold())
                                    .foregroundStyle(colorForAccountType(acc.type))
                                Text(acc.name)
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .privacySensitive()
                                Spacer(minLength: 0)
                                Label("Add Expense", systemImage: "plus.circle.fill")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Self.brandBlue)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }

            if let lastStatus = entry.lastStatus {
                Text("Last: \(lastStatus)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive()
            }
        }
        .padding(2)
    }

    private func colorForAccountType(_ type: String) -> Color {
        switch type.lowercased() {
        case "credit card", "credit_card":
            return Color(red: 0.882, green: 0.114, blue: 0.282)
        case "savings":
            return Color(red: 0.020, green: 0.588, blue: 0.412)
        default:
            return Color(red: 0.008, green: 0.518, blue: 0.780)
        }
    }
}

/// Medium Home Screen widget showing up to 3 individually configurable Left / Middle / Right cards.
/// Keeps the original `kind` so existing Medium widgets upgrade in place to the 3-slot Edit Widget picker.
struct PlannedWalletThreeCardWidget: Widget {
    let kind: String = "PlannedWalletQuickExpenseWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: ConfigureThreeCardWidgetIntent.self,
            provider: ThreeCardExpenseProvider()
        ) { entry in
            QuickExpenseWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Quick Expense (3 Cards)")
        .description("Pick up to 3 credit cards or bank accounts for one-tap expense entry once your iPhone is unlocked.")
        .supportedFamilies([.systemMedium])
    }
}

/// Small Home Screen and Lock Screen widget with a single configurable card/account picker.
struct PlannedWalletSingleCardWidget: Widget {
    let kind: String = "PlannedWalletSingleCardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: ConfigureSingleCardWidgetIntent.self,
            provider: SingleCardExpenseProvider()
        ) { entry in
            QuickExpenseWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Quick Expense (Single Card)")
        .description("Pick a single credit card or bank account for one-tap Home Screen or Lock Screen expense entry.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct PlannedWalletWidgetBundle: WidgetBundle {
    var body: some Widget {
        PlannedWalletThreeCardWidget()
        PlannedWalletSingleCardWidget()
    }
}
