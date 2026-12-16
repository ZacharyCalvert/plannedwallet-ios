import SwiftUI

private enum IncomeEditorMode: Identifiable {
    case create
    case edit(RecurringTransactionDTO)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let item): return "edit-\(item.id)"
        }
    }
}

struct IncomesListView: View {
    @EnvironmentObject private var store: SessionStore

    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""
    @State private var statusBanner: String = ""
    @State private var editorMode: IncomeEditorMode?
    @State private var applyingIncome: RecurringTransactionDTO?

    private var allIncomes: [RecurringTransactionDTO] {
        BudgetCalculations.sortRecurringForDisplay(
            store.recurringTransactions.filter { $0.amount > 0 }
        )
    }

    private var filteredIncomes: [RecurringTransactionDTO] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return allIncomes }
        return allIncomes.filter {
            $0.displayLabel.localizedCaseInsensitiveContains(query) ||
            $0.entity.localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query) ||
            $0.frequency.localizedCaseInsensitiveContains(query)
        }
    }

    private var summary: IncomeSummaryMetrics {
        BudgetCalculations.computeIncomeSummary(incomes: allIncomes)
    }

    private var accountNames: [String: String] {
        Dictionary(uniqueKeysWithValues: store.accounts.map { ($0.id, $0.name) })
    }

    private var categoryNames: [String: String] {
        Dictionary(uniqueKeysWithValues: store.categories.map { ($0.id, $0.name) })
    }

    var body: some View {
        Group {
            if isLoading && store.recurringTransactions.isEmpty {
                ProgressView("Loading income...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if allIncomes.isEmpty && errorMessage.isEmpty {
                ContentUnavailableView {
                    Label("No Recurring Income Yet", systemImage: "dollarsign.arrow.circlepath")
                } description: {
                    Text("Track paychecks and recurring deposits to see estimated monthly income and recommended daily spending.")
                } actions: {
                    Button("Add Income") {
                        editorMode = .create
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    Section {
                        HStack(spacing: 10) {
                            MetricSummaryCard(
                                title: "Est. Monthly",
                                value: Formatters.currency(summary.estimatedMonthly),
                                subtitle: "\(summary.activeCount) source\(summary.activeCount == 1 ? "" : "s")",
                                valueColor: .green
                            )
                            MetricSummaryCard(
                                title: "Est. Annual",
                                value: Formatters.currency(summary.estimatedAnnual),
                                subtitle: summary.dueOrOverdueCount > 0
                                    ? "\(summary.dueOrOverdueCount) due soon"
                                    : "All up to date"
                            )
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                    }

                    if !statusBanner.isEmpty {
                        Section {
                            Label(statusBanner, systemImage: "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                        }
                    }

                    if !errorMessage.isEmpty {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section("Recurring Income") {
                        ForEach(filteredIncomes) { income in
                            IncomeListRow(
                                income: income,
                                accountName: income.accountID.flatMap { accountNames[$0] },
                                categoryName: income.categoryID.flatMap { categoryNames[$0] },
                                onEdit: { editorMode = .edit(income) },
                                onApply: { applyingIncome = income }
                            )
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $searchText, prompt: "Search income")
                .refreshable {
                    await refreshIncomes()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorMode = .create
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add Income")
            }
        }
        .sheet(item: $editorMode) { mode in
            switch mode {
            case .create:
                IncomeEditorSheet(
                    mode: .create,
                    accounts: store.accounts.filter { $0.kind.isTransactional },
                    categories: store.categories,
                    onSaved: { saved in
                        store.upsertRecurringTransaction(saved)
                        statusBanner = "Saved \(saved.displayLabel)."
                    },
                    onDeleted: { _ in }
                )
                .environmentObject(store)
            case .edit(let income):
                IncomeEditorSheet(
                    mode: .edit(income),
                    accounts: store.accounts.filter { $0.kind.isTransactional },
                    categories: store.categories,
                    onSaved: { saved in
                        store.upsertRecurringTransaction(saved)
                        statusBanner = "Updated \(saved.displayLabel)."
                    },
                    onDeleted: { deletedID in
                        store.recurringTransactions.removeAll { $0.id == deletedID }
                        statusBanner = "Deleted income entry."
                    }
                )
                .environmentObject(store)
            }
        }
        .sheet(item: $applyingIncome) { income in
            ApplyIncomeSheet(
                income: income,
                accounts: store.accounts.filter { $0.kind.isTransactional },
                onApplied: { response in
                    store.upsertRecurringTransaction(response.recurringTransaction)
                    statusBanner = "Recorded \(Formatters.currency(response.record.value)) deposit for \(income.displayLabel)."
                    Task { await store.refreshAccountBalancePreviews() }
                }
            )
            .environmentObject(store)
        }
        .task(id: store.standardToken) {
            guard store.isSignedIn, store.recurringTransactions.isEmpty else { return }
            await refreshIncomes()
        }
    }

    private func refreshIncomes() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        if let err = await store.refreshSignedInCatalog() {
            errorMessage = err
        }
    }
}

private struct IncomeListRow: View {
    let income: RecurringTransactionDTO
    let accountName: String?
    let categoryName: String?
    let onEdit: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onEdit) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(income.displayLabel)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            dueBadge
                        }
                        if income.entity.caseInsensitiveCompare(income.displayLabel) != .orderedSame {
                            Text(income.entity)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 6) {
                            Text(BudgetCalculations.formatIntervalLabel(frequency: income.frequency, interval: income.interval))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let accountName, !accountName.isEmpty {
                                Text("• \(accountName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if let categoryName, !categoryName.isEmpty {
                                Text(categoryName)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.green.opacity(0.12))
                                    .foregroundStyle(.green)
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 3) {
                        Text("+\(Formatters.currency(income.amount))")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.green)
                        if let due = income.nextDueDate, !due.isEmpty {
                            Text("Next \(Formatters.displayDate(fromISO: due))")
                                .font(.caption2)
                                .foregroundStyle(income.dueStatus == "overdue" ? .red : .secondary)
                        } else if let last = income.lastDateApplied, !last.isEmpty {
                            Text("Last \(Formatters.displayDate(fromISO: last))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack {
                if let last = income.lastDateApplied, !last.isEmpty {
                    Text("Last received \(Formatters.displayDate(fromISO: last))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onApply) {
                    Label("Mark Received", systemImage: "checkmark.circle")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.green)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var dueBadge: some View {
        switch income.dueStatus.lowercased() {
        case "overdue":
            Text("Overdue")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.red.opacity(0.15))
                .foregroundStyle(.red)
                .clipShape(Capsule())
        case "upcoming":
            Text("Due Soon")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.orange.opacity(0.15))
                .foregroundStyle(.orange)
                .clipShape(Capsule())
        default:
            EmptyView()
        }
    }
}

private struct ApplyIncomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SessionStore

    let income: RecurringTransactionDTO
    let accounts: [AccountDTO]
    let onApplied: (RecurringTransactionApplyResponse) -> Void

    @State private var selectedAccountID: String = ""
    @State private var receivedDate: Date = Date()
    @State private var markCleared: Bool = true
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Deposit Details") {
                    LabeledContent("Income", value: income.displayLabel)
                    LabeledContent("Amount") {
                        Text("+\(Formatters.currency(income.amount))")
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                    Picker("Deposit Account", selection: $selectedAccountID) {
                        Text("Select Account").tag("")
                        ForEach(accounts) { acc in
                            Text(acc.name).tag(acc.id)
                        }
                    }
                    DatePicker("Date Received", selection: $receivedDate, displayedComponents: .date)
                    Toggle("Mark as Cleared", isOn: $markCleared)
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Mark Income Received")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submitApply() }
                    } label: {
                        if isSubmitting { ProgressView() } else { Text("Record").fontWeight(.semibold) }
                    }
                    .disabled(isSubmitting || selectedAccountID.isEmpty)
                }
            }
            .onAppear {
                selectedAccountID = income.accountID ?? accounts.first?.id ?? ""
            }
        }
    }

    private func submitApply() async {
        guard store.isSignedIn, !selectedAccountID.isEmpty else { return }
        isSubmitting = true
        errorMessage = ""
        defer { isSubmitting = false }

        let dateISO = Formatters.isoString(from: receivedDate)
        let payload = RecurringTransactionApplyRequest(
            accountID: selectedAccountID,
            date: dateISO,
            dateCleared: markCleared ? dateISO : nil
        )

        do {
            let response = try await APIClient.shared.applyRecurringTransaction(
                token: store.standardToken,
                recurringID: income.id,
                payload: payload
            )
            store.recordActivityAndMaybeRefresh()
            onApplied(response)
            dismiss()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
