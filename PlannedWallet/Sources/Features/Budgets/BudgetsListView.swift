import SwiftUI

struct BudgetsListView: View {
    @EnvironmentObject private var store: SessionStore

    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var filteredBudgets: [BudgetDTO] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.budgets }
        return store.budgets.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query) ||
            $0.kind.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    private var recommendedDaily: RecommendedDailySpend? {
        guard !store.recurringTransactions.isEmpty else { return nil }
        let rec = BudgetCalculations.computeRecommendedDailySpend(recurringTransactions: store.recurringTransactions)
        return (rec.dailyIncome > 0 || rec.dailyBills > 0) ? rec : nil
    }

    var body: some View {
        Group {
            if isLoading && store.budgets.isEmpty {
                ProgressView("Loading budgets...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !errorMessage.isEmpty && store.budgets.isEmpty {
                ContentUnavailableView {
                    Label("Unable to Load Budgets", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") {
                        Task { await refreshBudgets() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if store.budgets.isEmpty {
                ContentUnavailableView(
                    "No Budgets Yet",
                    systemImage: "gauge.with.dots.needle.33percent",
                    description: Text("Create a Budget by Spend or Budget by Ledger on Planned Wallet to track daily spending limits and savings here.")
                )
            } else {
                List {
                    if let rec = recommendedDaily {
                        Section("Recurring Cash Flow Reference") {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Recommended Daily Limit")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(Formatters.currency(rec.recommendedLimit))
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(rec.recommendedLimit >= 0 ? .green : .red)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("+\(Formatters.currency(rec.dailyIncome))/day income")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.green)
                                    Text("-\(Formatters.currency(rec.dailyBills))/day bills")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if !errorMessage.isEmpty {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section("Your Budgets") {
                        ForEach(filteredBudgets) { budget in
                            NavigationLink(value: budget) {
                                BudgetListRow(budget: budget)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $searchText, prompt: "Search budgets")
                .refreshable {
                    await refreshBudgets()
                }
            }
        }
        .navigationDestination(for: BudgetDTO.self) { budget in
            BudgetDetailView(budget: budget)
        }
        .task(id: store.standardToken) {
            guard store.isSignedIn, store.budgets.isEmpty else { return }
            await refreshBudgets()
        }
    }

    private func refreshBudgets() async {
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

private struct BudgetListRow: View {
    let budget: BudgetDTO

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill((budget.kind == .ledger ? Color.teal : Color.blue).opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: budget.kind == .ledger ? "list.bullet.rectangle.portrait.fill" : "gauge.with.dots.needle.33percent")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(budget.kind == .ledger ? .teal : .blue)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(budget.name)
                    .font(.headline)
                    .lineLimit(1)
                if !budget.description.isEmpty {
                    Text(budget.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(budget.kind.displayName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(budget.kind == .ledger ? .teal : .blue)
                    if let start = budget.startDate, !start.isEmpty {
                        Text("• Since \(Formatters.displayDate(fromISO: start))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("• \(budget.accountIDs.count) account\(budget.accountIDs.count == 1 ? "" : "s")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(Formatters.currency(budget.dailySpendLimit))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text("per day")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}
