import SwiftUI

struct AccountsListView: View {
    @EnvironmentObject private var store: SessionStore

    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var filteredAccounts: [AccountDTO] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.accounts }
        return store.accounts.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query) ||
            $0.kind.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    private var groupedSections: [(title: String, accounts: [AccountDTO])] {
        let groups: [(String, (AccountKind) -> Bool)] = [
            ("Banking", { $0 == .checking || $0 == .savings }),
            ("Credit Cards", { $0 == .creditCard }),
            ("Snapshots & Assets", { $0 == .snapshot || $0 == .asset }),
            ("Loans", { $0 == .loan }),
            ("Other", { $0 == .unknown })
        ]
        return groups.compactMap { title, predicate in
            let matches = filteredAccounts.filter { predicate($0.kind) }
            return matches.isEmpty ? nil : (title, matches)
        }
    }

    var body: some View {
        Group {
            if isLoading && store.accounts.isEmpty {
                ProgressView("Loading accounts...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !errorMessage.isEmpty && store.accounts.isEmpty {
                ContentUnavailableView {
                    Label("Unable to Load Accounts", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") {
                        Task { await refreshAll() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if store.accounts.isEmpty {
                ContentUnavailableView(
                    "No Accounts Yet",
                    systemImage: "building.columns",
                    description: Text("Create your first account on Planned Wallet to view ledgers, balances, and perspectives here.")
                )
            } else {
                List {
                    if !store.readOnlyBanner.isEmpty {
                        Section {
                            Label(store.readOnlyBanner, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }

                    if !errorMessage.isEmpty {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    ForEach(groupedSections, id: \.title) { section in
                        Section(section.title) {
                            ForEach(section.accounts) { account in
                                NavigationLink(value: account) {
                                    AccountListRow(
                                        account: account,
                                        balancePreview: store.accountBalances[account.id]
                                    )
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $searchText, prompt: "Search accounts")
                .refreshable {
                    await refreshAll()
                }
            }
        }
        .navigationDestination(for: AccountDTO.self) { account in
            AccountDetailView(account: account)
        }
        .task(id: store.standardToken) {
            guard store.isSignedIn else { return }
            if store.accounts.isEmpty {
                await refreshAll()
            } else if store.accountBalances.isEmpty {
                await store.refreshAccountBalancePreviews()
            }
        }
    }

    private func refreshAll() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        if let err = await store.refreshSignedInCatalog() {
            errorMessage = err
            return
        }
        await store.refreshAccountBalancePreviews()
    }
}

private struct AccountListRow: View {
    let account: AccountDTO
    let balancePreview: Double?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(account.kind.tintColor.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: account.kind.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(account.kind.tintColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(account.name)
                    .font(.headline)
                    .lineLimit(1)
                if !account.description.isEmpty {
                    Text(account.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(account.kind.displayName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(account.kind.tintColor)
                    if let alertOn = account.alertOn, !alertOn.isEmpty {
                        Text("• Due \(Formatters.displayDate(fromISO: alertOn))")
                            .font(.caption2)
                            .foregroundStyle(alertOn <= Formatters.todayISO() ? .red : .secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            if let balancePreview {
                Text(Formatters.currency(balancePreview))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(balanceColor(balancePreview))
            } else {
                ProgressView()
                    .scaleEffect(0.75)
            }
        }
        .padding(.vertical, 3)
    }

    private func balanceColor(_ value: Double) -> Color {
        if account.kind == .loan {
            return value > 0 ? .purple : .green
        }
        if value < 0 { return .red }
        return .primary
    }
}
