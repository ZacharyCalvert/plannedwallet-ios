import Charts
import SwiftUI

private enum BudgetDetailTab: String, CaseIterable, Identifiable {
    case trend = "Trend"
    case ledger = "Ledger"
    case expenses = "Expenses"

    var id: String { rawValue }
}

private enum BudgetEntrySheetMode: Identifiable {
    case create
    case edit(BudgetLedgerEntryDTO)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let entry): return "edit-\(entry.id)"
        }
    }
}

struct BudgetDetailView: View {
    @EnvironmentObject private var store: SessionStore

    let budget: BudgetDTO

    @State private var selectedWindow: BudgetWindow
    @State private var selectedTab: BudgetDetailTab = .trend
    @State private var recordsByAccountID: [String: [CheckingRecordDTO]] = [:]
    @State private var ledgerEntries: [BudgetLedgerEntryDTO] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""
    @State private var searchText: String = ""
    @State private var sheetMode: BudgetEntrySheetMode?

    init(budget: BudgetDTO) {
        self.budget = budget
        _selectedWindow = State(initialValue: budget.kind == .ledger ? .all : .days30)
    }

    private var availableWindows: [BudgetWindow] {
        budget.kind == .ledger ? BudgetWindow.ledgerWindows : BudgetWindow.spendWindows
    }

    private var summary: BudgetSpendSummary {
        if budget.kind == .ledger {
            return BudgetCalculations.computeBudgetLedgerSummary(
                budget: budget,
                window: selectedWindow,
                entries: ledgerEntries,
                accounts: store.accounts,
                categories: store.categories
            )
        }
        return BudgetCalculations.computeBudgetSpendSummary(
            budget: budget,
            window: selectedWindow,
            recordsByAccountID: recordsByAccountID,
            accounts: store.accounts,
            categories: store.categories
        )
    }

    private var filteredLedgerRows: [BudgetLedgerRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return summary.ledgerEntries }
        return summary.ledgerEntries.filter {
            $0.entity.localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query) ||
            $0.categoryName.localizedCaseInsensitiveContains(query) ||
            $0.accountName.localizedCaseInsensitiveContains(query)
        }
    }

    private var rawEntryByID: [String: BudgetLedgerEntryDTO] {
        Dictionary(uniqueKeysWithValues: ledgerEntries.map { ($0.id, $0) })
    }

    private var expenseBreakdown: [CategoryBreakdownRow] {
        BudgetCalculations.expenseBreakdown(from: summary)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerSection

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Picker("Window", selection: $selectedWindow) {
                    ForEach(availableWindows) { window in
                        Text(window.label).tag(window)
                    }
                }
                .pickerStyle(.segmented)

                Picker("View", selection: $selectedTab) {
                    ForEach(BudgetDetailTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                if isLoading && ledgerEntries.isEmpty && recordsByAccountID.isEmpty {
                    ProgressView("Loading budget data...")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    switch selectedTab {
                    case .trend:
                        BudgetSavingsChartCard(summary: summary)
                    case .ledger:
                        ledgerTabContent
                    case .expenses:
                        ExpenseBreakdownSection(
                            rows: expenseBreakdown,
                            emptyMessage: "No expenses recorded in this budget window."
                        )
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(budget.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if budget.kind == .ledger {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sheetMode = .create
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Ledger Entry")
                }
            }
        }
        .sheet(item: $sheetMode) { mode in
            switch mode {
            case .create:
                BudgetLedgerEntrySheet(
                    budget: budget,
                    mode: .create,
                    accounts: store.accounts.filter { $0.kind.isTransactional },
                    categories: store.categories.filter { !budget.excludedCategoryIDs.contains($0.id) },
                    onSaved: { _ in Task { await loadData() } },
                    onDeleted: { _ in }
                )
                .environmentObject(store)
            case .edit(let entry):
                BudgetLedgerEntrySheet(
                    budget: budget,
                    mode: .edit(entry),
                    accounts: store.accounts.filter { $0.kind.isTransactional },
                    categories: store.categories.filter { !budget.excludedCategoryIDs.contains($0.id) },
                    onSaved: { _ in Task { await loadData() } },
                    onDeleted: { deletedID in
                        ledgerEntries.removeAll { $0.id == deletedID }
                    }
                )
                .environmentObject(store)
            }
        }
        .refreshable {
            await loadData()
        }
        .task(id: budget.id) {
            await loadData()
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    budget.kind.displayName,
                    systemImage: budget.kind == .ledger ? "list.bullet.rectangle.portrait.fill" : "gauge.with.dots.needle.33percent"
                )
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((budget.kind == .ledger ? Color.teal : Color.blue).opacity(0.14))
                .foregroundStyle(budget.kind == .ledger ? .teal : .blue)
                .clipShape(Capsule())

                Spacer()

                Text("\(Formatters.displayDate(fromISO: summary.startDate)) – \(Formatters.displayDate(fromISO: summary.endDate))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !budget.description.isEmpty {
                Text(budget.description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                MetricSummaryCard(
                    title: summary.netSavings >= 0 ? "Net Saved" : "Overspent",
                    value: Formatters.currency(summary.netSavings),
                    subtitle: "Allowance \(Formatters.currency(summary.totalAllowance))",
                    valueColor: summary.netSavings >= 0 ? .green : .red
                )
                MetricSummaryCard(
                    title: "Total Spend",
                    value: Formatters.currency(summary.totalSpend),
                    subtitle: "Limit \(Formatters.currency(budget.dailySpendLimit))/day"
                )
                MetricSummaryCard(
                    title: "On-Budget Days",
                    value: "\(summary.daysOnBudget) / \(summary.daysTracked)",
                    subtitle: summary.daysOffBudget == 0
                        ? "Every day on target"
                        : "\(summary.daysOffBudget) day\(summary.daysOffBudget == 1 ? "" : "s") over",
                    valueColor: summary.daysOffBudget == 0 ? .green : .primary
                )
                MetricSummaryCard(
                    title: "Entries",
                    value: "\(summary.ledgerEntries.count)",
                    subtitle: budget.excludedCategoryIDs.isEmpty
                        ? "All categories"
                        : "\(budget.excludedCategoryIDs.count) excluded"
                )
            }
        }
    }

    private var ledgerTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter merchant, category, or account", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if filteredLedgerRows.isEmpty {
                ContentUnavailableView(
                    "No Entries in Window",
                    systemImage: "list.bullet.rectangle",
                    description: Text(
                        budget.kind == .ledger
                            ? "Tap + to add a budget ledger entry or choose a wider date window."
                            : "No matching spend records found in this window."
                    )
                )
                .frame(minHeight: 160)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredLedgerRows.enumerated()), id: \.element.id) { index, row in
                        Group {
                            if budget.kind == .ledger, let rawEntry = rawEntryByID[row.id] {
                                Button {
                                    sheetMode = .edit(rawEntry)
                                } label: {
                                    BudgetLedgerRowView(row: row, isEditable: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                BudgetLedgerRowView(row: row, isEditable: false)
                            }
                        }

                        if index < filteredLedgerRows.count - 1 {
                            Divider().padding(.leading, 14)
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func loadData() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        let token = store.standardToken
        if budget.kind == .ledger {
            do {
                ledgerEntries = try await APIClient.shared.fetchBudgetLedgerEntries(
                    token: token,
                    budgetID: budget.id
                )
            } catch let err as APIError {
                store.handleGlobalAPIError(err)
                errorMessage = err.localizedDescription
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            var fetched: [String: [CheckingRecordDTO]] = [:]
            await withTaskGroup(of: (String, [CheckingRecordDTO]).self) { group in
                for accountID in budget.accountIDs {
                    group.addTask {
                        let recs = (try? await APIClient.shared.fetchCheckingRecords(token: token, accountID: accountID)) ?? []
                        return (accountID, recs)
                    }
                }
                for await (accountID, recs) in group {
                    fetched[accountID] = recs
                }
            }
            recordsByAccountID = fetched
        }
    }
}

private struct BudgetSavingsChartCard: View {
    let summary: BudgetSpendSummary

    @State private var selectedDate: Date?

    private var activePoint: BudgetDailyPoint? {
        guard let selectedDate, !summary.dailyPoints.isEmpty else { return nil }
        return summary.dailyPoints.min(by: {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        })
    }

    private var lineColor: Color {
        summary.netSavings >= 0 ? .green : .red
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cumulative Savings vs. Overspend")
                    .font(.headline)
                if let active = activePoint {
                    Text("\(Formatters.displayDate(fromISO: active.isoDate)): Spent \(Formatters.currency(active.spend)) • Net \(Formatters.currency(active.cumulativeSaved))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(active.cumulativeSaved >= 0 ? .green : .red)
                } else {
                    Text("Daily allowance \(Formatters.currency(summary.dailyPoints.first?.dailyLimit ?? 0)) across \(summary.daysTracked) day\(summary.daysTracked == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if summary.dailyPoints.isEmpty {
                ContentUnavailableView(
                    "No Days Tracked Yet",
                    systemImage: "chart.xyaxis.line",
                    description: Text("This budget's start date is in the future.")
                )
                .frame(minHeight: 150)
            } else {
                Chart {
                    RuleMark(y: .value("Break-even", 0))
                        .foregroundStyle(.secondary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    ForEach(summary.dailyPoints) { point in
                        AreaMark(
                            x: .value("Date", point.date),
                            y: .value("Cumulative Saved", point.cumulativeSaved)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [lineColor.opacity(0.24), lineColor.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Cumulative Saved", point.cumulativeSaved)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .foregroundStyle(lineColor)
                    }

                    if let active = activePoint {
                        RuleMark(x: .value("Selected", active.date))
                            .foregroundStyle(.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        PointMark(
                            x: .value("Date", active.date),
                            y: .value("Cumulative Saved", active.cumulativeSaved)
                        )
                        .foregroundStyle(active.cumulativeSaved >= 0 ? .green : .red)
                        .symbolSize(64)
                    }
                }
                .chartXSelection(value: $selectedDate)
                .frame(height: 210)

                Text("Drag along the chart to inspect daily spend and cumulative savings.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct BudgetLedgerRowView: View {
    let row: BudgetLedgerRow
    let isEditable: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.entity.isEmpty ? row.accountName : row.entity)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(Formatters.displayDate(fromISO: row.dateSent))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("• \(row.accountName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(row.categoryName)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                        .lineLimit(1)
                }
                if !row.description.isEmpty {
                    Text(row.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(Formatters.currency(-row.amountSpent))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(row.amountSpent > 0 ? .red : .green)
                if isEditable {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
