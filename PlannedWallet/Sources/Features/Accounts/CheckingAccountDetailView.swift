import SwiftUI

private enum CheckingDetailTab: String, CaseIterable, Identifiable {
    case ledger = "Ledger"
    case trend = "Trend"
    case expenses = "Expenses"

    var id: String { rawValue }
}

private enum RecordStatusFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case pending = "Pending"
    case cleared = "Cleared"

    var id: String { rawValue }
}

private enum EditorPresentation: Identifiable {
    case create
    case edit(CheckingRecordDTO)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let record): return "edit-\(record.id)"
        }
    }
}

struct CheckingAccountDetailView: View {
    @EnvironmentObject private var store: SessionStore

    let account: AccountDTO

    @State private var records: [CheckingRecordDTO] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""
    @State private var selectedTab: CheckingDetailTab = .ledger
    @State private var statusFilter: RecordStatusFilter = .all
    @State private var searchText: String = ""
    @State private var editorPresentation: EditorPresentation?

    private var totals: CheckingBalanceTotals {
        LedgerCalculations.computeCheckingTotals(records)
    }

    private var computedRows: [CheckingRecordRow] {
        LedgerCalculations.computeCheckingRows(records)
    }

    private var categoryNames: [String: String] {
        Dictionary(uniqueKeysWithValues: store.categories.map { ($0.id, $0.name) })
    }

    private var filteredRows: [CheckingRecordRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return computedRows.filter { row in
            switch statusFilter {
            case .all: break
            case .pending: if row.record.isCleared { return false }
            case .cleared: if !row.record.isCleared { return false }
            }
            guard !query.isEmpty else { return true }
            let catName = row.record.categoryID.flatMap { categoryNames[$0] } ?? ""
            return row.record.entity.localizedCaseInsensitiveContains(query) ||
                row.record.description.localizedCaseInsensitiveContains(query) ||
                catName.localizedCaseInsensitiveContains(query) ||
                row.record.dateSent.localizedCaseInsensitiveContains(query)
        }
    }

    private var trendPoints: [DatedValuePoint] {
        LedgerCalculations.computeCheckingTrend(records)
    }

    private var expenseBreakdown: [CategoryBreakdownRow] {
        LedgerCalculations.computeExpenseBreakdown(records: records, categories: store.categories)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerCard

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Picker("View", selection: $selectedTab) {
                    ForEach(CheckingDetailTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                if isLoading && records.isEmpty {
                    ProgressView("Loading transactions...")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    switch selectedTab {
                    case .ledger:
                        ledgerSection
                    case .trend:
                        TrendLineChartCard(
                            title: "Balance Trend",
                            points: trendPoints,
                            tint: account.kind.tintColor,
                            emptyMessage: "Add at least two dates of transactions to view a balance trend."
                        )
                    case .expenses:
                        ExpenseBreakdownSection(
                            rows: expenseBreakdown,
                            emptyMessage: "No expense transactions recorded for this account yet."
                        )
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await loadRecords()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorPresentation = .create
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add Record")
            }
        }
        .sheet(item: $editorPresentation) { presentation in
            switch presentation {
            case .create:
                RecordEditorSheet(
                    account: account,
                    mode: .create,
                    categories: store.categories,
                    onSaved: { _ in
                        Task { await loadRecords() }
                    },
                    onDeleted: { _ in }
                )
                .environmentObject(store)
            case .edit(let record):
                RecordEditorSheet(
                    account: account,
                    mode: .edit(record),
                    categories: store.categories,
                    onSaved: { _ in
                        Task { await loadRecords() }
                    },
                    onDeleted: { deletedID in
                        records.removeAll { $0.id == deletedID }
                        store.accountBalances[account.id] = LedgerCalculations.computeCheckingTotals(records).sentBalance
                    }
                )
                .environmentObject(store)
            }
        }
        .task(id: account.id) {
            await loadRecords()
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AccountKindBadge(kind: account.kind)
                Spacer()
                if let alertOn = account.alertOn, !alertOn.isEmpty {
                    let overdue = alertOn <= Formatters.todayISO()
                    Label(
                        "Due \(Formatters.displayDate(fromISO: alertOn))",
                        systemImage: overdue ? "bell.badge.fill" : "bell"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(overdue ? .red : .secondary)
                }
            }

            if !account.description.isEmpty {
                Text(account.description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                MetricSummaryCard(
                    title: "Sent Balance",
                    value: Formatters.currency(totals.sentBalance),
                    subtitle: "\(records.count) total record\(records.count == 1 ? "" : "s")",
                    valueColor: totals.sentBalance < 0 ? .red : .green
                )
                MetricSummaryCard(
                    title: "Cleared Balance",
                    value: Formatters.currency(totals.clearedBalance),
                    subtitle: totals.pendingCount == 0
                        ? "All cleared"
                        : "\(totals.pendingCount) pending",
                    valueColor: totals.clearedBalance < 0 ? .red : .primary
                )
            }
        }
    }

    private var ledgerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter merchant, note, or category", text: $searchText)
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
            }

            Picker("Status", selection: $statusFilter) {
                ForEach(RecordStatusFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            if filteredRows.isEmpty {
                ContentUnavailableView(
                    records.isEmpty ? "No Transactions Yet" : "No Matching Transactions",
                    systemImage: "list.bullet.rectangle",
                    description: Text(
                        records.isEmpty
                            ? "Tap + to add your first transaction."
                            : "Try clearing your search or status filter."
                    )
                )
                .frame(minHeight: 180)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredRows.enumerated()), id: \.element.id) { index, row in
                        Button {
                            editorPresentation = .edit(row.record)
                        } label: {
                            CheckingRecordRowView(
                                row: row,
                                categoryName: row.record.categoryID.flatMap { categoryNames[$0] }
                            )
                        }
                        .buttonStyle(.plain)

                        if index < filteredRows.count - 1 {
                            Divider().padding(.leading, 14)
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func loadRecords() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let fetched = try await APIClient.shared.fetchCheckingRecords(
                token: store.standardToken,
                accountID: account.id
            )
            records = fetched
            store.accountBalances[account.id] = LedgerCalculations.computeCheckingTotals(fetched).sentBalance
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CheckingRecordRowView: View {
    let row: CheckingRecordRow
    let categoryName: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.record.entity)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if row.record.isReconciled {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    Text(Formatters.displayDate(fromISO: row.record.dateSent))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let cleared = row.record.dateCleared, !cleared.isEmpty {
                        Label("Cleared", systemImage: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    } else {
                        Text("Pending")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.15))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }

                    if let categoryName, !categoryName.isEmpty {
                        Text(categoryName)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                            .lineLimit(1)
                    }
                }

                if !row.record.description.isEmpty {
                    Text(row.record.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text(Formatters.currency(row.record.value))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(row.record.value < 0 ? .red : .green)
                Text("Bal \(Formatters.currency(row.runningBalance))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
