import SwiftUI

struct PerspectivesListView: View {
    @EnvironmentObject private var store: SessionStore

    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var filteredPerspectives: [PerspectiveDTO] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.perspectives }
        return store.perspectives.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Group {
            if isLoading && store.perspectives.isEmpty {
                ProgressView("Loading perspectives...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !errorMessage.isEmpty && store.perspectives.isEmpty {
                ContentUnavailableView {
                    Label("Unable to Load Perspectives", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") {
                        Task { await refreshPerspectives() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if store.perspectives.isEmpty {
                ContentUnavailableView(
                    "No Perspectives Yet",
                    systemImage: "chart.xyaxis.line",
                    description: Text("Create a Perspective on Planned Wallet to review combined balances, trends, and category spend across multiple accounts.")
                )
            } else {
                List {
                    if !errorMessage.isEmpty {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        ForEach(filteredPerspectives) { perspective in
                            NavigationLink(value: perspective) {
                                PerspectiveListRow(
                                    perspective: perspective,
                                    currentUserID: store.claims?.userID
                                )
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $searchText, prompt: "Search perspectives")
                .refreshable {
                    await refreshPerspectives()
                }
            }
        }
        .navigationDestination(for: PerspectiveDTO.self) { perspective in
            PerspectiveDetailView(perspective: perspective)
        }
        .navigationDestination(for: AccountDTO.self) { account in
            AccountDetailView(account: account)
        }
        .task(id: store.standardToken) {
            guard store.isSignedIn, store.perspectives.isEmpty else { return }
            await refreshPerspectives()
        }
    }

    private func refreshPerspectives() async {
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

private struct PerspectiveListRow: View {
    let perspective: PerspectiveDTO
    let currentUserID: String?

    private var isSharedWithMe: Bool {
        guard let currentUserID else { return false }
        return perspective.userID != currentUserID
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(perspective.name)
                        .font(.headline)
                        .lineLimit(1)
                    if isSharedWithMe {
                        Text(perspective.accessLevel.capitalized)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15))
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }
                }

                if !perspective.description.isEmpty {
                    Text(perspective.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if let count = perspective.accountIDs?.count {
                    Text("\(count) linked account\(count == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
