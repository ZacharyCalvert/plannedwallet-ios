import SwiftUI

private enum PerspectiveDetailTab: String, CaseIterable, Identifiable {
    case trend = "Trend"
    case accounts = "Accounts"
    case categories = "Categories"

    var id: String { rawValue }
}

struct PerspectiveDetailView: View {
    @EnvironmentObject private var store: SessionStore

    let perspective: PerspectiveDTO

    @State private var viewData: PerspectiveViewDTO?
    @State private var linkedRecords: [CheckingRecordDTO] = []
    @State private var isLoading: Bool = false
    @State private var isLoadingCategories: Bool = false
    @State private var isTogglingEarmarks: Bool = false
    @State private var errorMessage: String = ""
    @State private var selectedTab: PerspectiveDetailTab = .trend

    private var availableTabs: [PerspectiveDetailTab] {
        if viewData?.settings.showCategories == true {
            return [.trend, .accounts, .categories]
        }
        return [.trend, .accounts]
    }

    private var isOwner: Bool {
        guard let userID = store.claims?.userID else { return false }
        return (viewData?.perspective.userID ?? perspective.userID) == userID
    }

    private var earmarkedBills: [RecurringTransactionDTO] {
        (viewData?.recurringTransactions ?? []).filter { $0.earmark && $0.amount < 0 }
    }

    private var totalEarmarked: Double {
        let sum = earmarkedBills.reduce(0.0) { $0 + max(0, $1.earmarkedAmount) }
        return (sum * 100).rounded() / 100
    }

    private var trendPoints: [DatedValuePoint] {
        (viewData?.trend ?? []).compactMap { point in
            guard let date = LedgerCalculations.dateFromISO(point.date) else { return nil }
            return DatedValuePoint(isoDate: point.date, date: date, value: point.totalValue)
        }
    }

    private var latestAccountContributions: [String: Double] {
        viewData?.trend?.last?.accountValues ?? [:]
    }

    private var expenseBreakdown: [CategoryBreakdownRow] {
        LedgerCalculations.computeExpenseBreakdown(records: linkedRecords, categories: store.categories)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if isLoading && viewData == nil {
                    ProgressView("Loading perspective...")
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if let viewData {
                    heroHeader(viewData)

                    Picker("Section", selection: $selectedTab) {
                        ForEach(availableTabs) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch selectedTab {
                    case .trend:
                        trendTabContent(viewData)
                    case .accounts:
                        accountsTabContent(viewData)
                    case .categories:
                        categoriesTabContent
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(viewData?.perspective.name ?? perspective.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadPerspectiveView()
        }
        .task(id: perspective.id) {
            await loadPerspectiveView()
        }
    }

    @ViewBuilder
    private func heroHeader(_ data: PerspectiveViewDTO) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !data.perspective.description.isEmpty {
                Text(data.perspective.description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            let showEarmarkSuffix = data.settings.showEarmarks && !earmarkedBills.isEmpty
            MetricSummaryCard(
                title: showEarmarkSuffix ? "Aggregate Value (After Earmarks)" : "Aggregate Value",
                value: Formatters.currency(data.currentTotalValue),
                subtitle: showEarmarkSuffix
                    ? "-\(Formatters.currency(totalEarmarked)) earmarked across \(earmarkedBills.count) bill\(earmarkedBills.count == 1 ? "" : "s")"
                    : "\((data.accounts ?? []).count) linked account\((data.accounts ?? []).count == 1 ? "" : "s")",
                valueColor: data.currentTotalValue < 0 ? .red : .green
            )

            if isOwner && !earmarkedBills.isEmpty {
                Toggle(
                    isOn: Binding(
                        get: { data.settings.showEarmarks },
                        set: { nextVal in
                            Task { await toggleEarmarks(nextVal) }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show with Earmarks")
                            .font(.subheadline.weight(.medium))
                        Text("Deduct accrued earmarked bills from aggregate value")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(isTogglingEarmarks)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if data.averageDailySpend != nil || data.ruinedDate != nil || data.daysUntilRuined != nil {
                HStack(spacing: 10) {
                    if let avgSpend = data.averageDailySpend {
                        MetricSummaryCard(
                            title: data.settings.customDailySpend != nil ? "Custom Daily Spend" : "Avg Daily Spend",
                            value: Formatters.currency(avgSpend),
                            subtitle: "Per day"
                        )
                    }
                    if let days = data.daysUntilRuined {
                        MetricSummaryCard(
                            title: "Estimated Runway",
                            value: "\(days) day\(days == 1 ? "" : "s")",
                            subtitle: data.ruinedDate.map { "Until \(Formatters.displayDate(fromISO: $0))" },
                            valueColor: days < 30 ? .red : .primary
                        )
                    } else if let ruinedDate = data.ruinedDate {
                        MetricSummaryCard(
                            title: "Projected Depletion",
                            value: Formatters.displayDate(fromISO: ruinedDate)
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func trendTabContent(_ data: PerspectiveViewDTO) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            TrendLineChartCard(
                title: "Aggregate Trend",
                points: trendPoints,
                tint: .accentColor,
                emptyMessage: "Link accounts with historical records or snapshots to view an aggregate trend."
            )

            if let recurring = data.recurringTransactions, !recurring.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Linked Recurring Items")
                        .font(.headline)
                    VStack(spacing: 0) {
                        ForEach(Array(recurring.enumerated()), id: \.element.id) { index, item in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.displayLabel)
                                        .font(.subheadline.weight(.semibold))
                                    HStack(spacing: 6) {
                                        Text(item.frequency.capitalized)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if let due = item.nextDueDate, !due.isEmpty {
                                            Text("• Next \(Formatters.displayDate(fromISO: due))")
                                                .font(.caption)
                                                .foregroundStyle(item.dueStatus == "overdue" ? .red : .secondary)
                                        }
                                        if item.earmark {
                                            Text("Earmarked")
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Color.orange.opacity(0.15))
                                                .foregroundStyle(.orange)
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Formatters.currency(item.amount))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(item.amount < 0 ? .red : .green)
                                    if item.earmark && item.earmarkedAmount > 0 {
                                        Text("-\(Formatters.currency(item.earmarkedAmount)) accrued")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if index < recurring.count - 1 {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    @ViewBuilder
    private func accountsTabContent(_ data: PerspectiveViewDTO) -> some View {
        let accounts = LedgerCalculations.sortAccountsForDisplay(data.accounts ?? [])
        if accounts.isEmpty {
            ContentUnavailableView(
                "No Linked Accounts",
                systemImage: "building.columns",
                description: Text("Link accounts to this perspective on Planned Wallet to see their combined contributions.")
            )
            .frame(minHeight: 180)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                    NavigationLink(value: account) {
                        HStack(spacing: 12) {
                            Image(systemName: account.kind.systemImage)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(account.kind.tintColor)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(account.kind.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let value = latestAccountContributions[account.id] {
                                Text(Formatters.currency(value))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(value < 0 ? .red : .primary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < accounts.count - 1 {
                        Divider().padding(.leading, 52)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private var categoriesTabContent: some View {
        if isLoadingCategories && linkedRecords.isEmpty {
            ProgressView("Loading category breakdown...")
                .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            ExpenseBreakdownSection(
                rows: expenseBreakdown,
                emptyMessage: "No expense transactions found across the linked accounts in this perspective."
            )
        }
    }

    private func loadPerspectiveView() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let fetched = try await APIClient.shared.fetchPerspectiveView(
                token: store.standardToken,
                perspectiveID: perspective.id
            )
            viewData = fetched
            if !fetched.settings.showCategories && selectedTab == .categories {
                selectedTab = .trend
            }
            if fetched.settings.showCategories {
                await loadLinkedCategoryRecords(accounts: fetched.accounts ?? [])
            } else {
                linkedRecords = []
            }
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadLinkedCategoryRecords(accounts: [AccountDTO]) async {
        guard store.isSignedIn else { return }
        let transactional = accounts.filter { $0.kind.isTransactional }
        guard !transactional.isEmpty else {
            linkedRecords = []
            return
        }
        isLoadingCategories = true
        defer { isLoadingCategories = false }

        let token = store.standardToken
        var allRecords: [CheckingRecordDTO] = []
        await withTaskGroup(of: [CheckingRecordDTO].self) { group in
            for acc in transactional {
                group.addTask {
                    (try? await APIClient.shared.fetchCheckingRecords(token: token, accountID: acc.id)) ?? []
                }
            }
            for await batch in group {
                allRecords.append(contentsOf: batch)
            }
        }
        linkedRecords = allRecords
    }

    private func toggleEarmarks(_ nextVal: Bool) async {
        guard store.isSignedIn, let current = viewData else { return }
        isTogglingEarmarks = true
        errorMessage = ""
        defer { isTogglingEarmarks = false }

        let payload = PerspectiveSettingsInput(
            showFinancialTrend: current.settings.showFinancialTrend,
            showCategories: current.settings.showCategories,
            showEarmarks: nextVal,
            calculateAverageDailySpend: current.settings.calculateAverageDailySpend,
            trackRuinedDate: current.settings.trackRuinedDate,
            customDailySpend: current.settings.customDailySpend
        )

        do {
            _ = try await APIClient.shared.updatePerspectiveSettings(
                token: store.standardToken,
                perspectiveID: perspective.id,
                payload: payload
            )
            await loadPerspectiveView()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
