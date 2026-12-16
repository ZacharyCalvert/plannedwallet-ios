import SwiftUI

@main
struct PlannedWalletApp: App {
    @StateObject private var store = SessionStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootContentView()
                .environmentObject(store)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .task {
                    _ = await store.flushPendingQuickAddSubmissions()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.syncWidgetEnrollmentFromKeychain()
                        store.recordActivityAndMaybeRefresh()
                        Task {
                            _ = await store.flushPendingQuickAddSubmissions()
                        }
                    }
                }
        }
    }
}

private struct RootContentView: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        Group {
            if store.isWidgetEnrolled || store.isSignedIn {
                MainTabView()
            } else {
                AuthView()
            }
        }
        .sheet(item: $store.activeSheet) { sheet in
            switch sheet {
            case .signIn:
                AuthView()
                    .environmentObject(store)
            case .policyApproval:
                PolicyAgreementSheet()
                    .environmentObject(store)
                    .interactiveDismissDisabled()
            }
        }
    }
}

private struct MainTabView: View {
    @EnvironmentObject private var store: SessionStore

    private var showSessionTabs: Bool {
        store.isSignedIn && !store.needsPolicyApproval
    }

    private var showAccountDependentTabs: Bool {
        showSessionTabs && (!store.hasLoadedAccounts || !store.accounts.isEmpty)
    }

    var body: some View {
        TabView(selection: $store.selectedTab) {
            NavigationStack {
                QuickAddFormView(
                    preselectedAccountID: store.quickAddPreselectedAccountID,
                    focusTrigger: store.quickAddFocusTrigger
                )
                    .navigationTitle("Quick Expense")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            EnvironmentBadgeView()
                        }
                    }
            }
            .tabItem {
                Label("Quick Expense", systemImage: "creditcard.fill")
            }
            .tag(AppTab.quickAdd)

            if showSessionTabs {
                AccountsAndIncomeTab()
                    .tabItem {
                        Label("Accounts", systemImage: "building.columns.fill")
                    }
                    .tag(AppTab.accounts)
            }

            if showAccountDependentTabs {
                NavigationStack {
                    PerspectivesListView()
                        .navigationTitle("Perspectives")
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                EnvironmentBadgeView()
                            }
                        }
                }
                .tabItem {
                    Label("Perspectives", systemImage: "chart.xyaxis.line")
                }
                .tag(AppTab.perspectives)

                NavigationStack {
                    BudgetsListView()
                        .navigationTitle("Budgets")
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                EnvironmentBadgeView()
                            }
                        }
                }
                .tabItem {
                    Label("Budgets", systemImage: "gauge.with.dots.needle.33percent")
                }
                .tag(AppTab.budgets)
            }

            NavigationStack {
                SettingsView()
                    .navigationTitle("Account & Widget")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            EnvironmentBadgeView()
                        }
                    }
            }
            .tabItem {
                Label("Account", systemImage: "person.crop.circle")
            }
            .tag(AppTab.account)
        }
    }
}

private enum AccountsSubSection: String, CaseIterable, Identifiable {
    case accounts = "Accounts"
    case income = "Income"

    var id: String { rawValue }
}

private struct AccountsAndIncomeTab: View {
    @State private var section: AccountsSubSection = .accounts

    var body: some View {
        NavigationStack {
            Group {
                switch section {
                case .accounts:
                    AccountsListView()
                case .income:
                    IncomesListView()
                }
            }
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: $section) {
                        ForEach(AccountsSubSection.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 210)
                }
                ToolbarItem(placement: .topBarLeading) {
                    EnvironmentBadgeView()
                }
            }
        }
    }
}

struct EnvironmentBadgeView: View {
    var body: some View {
        if AppConfig.isStaging {
            Text("STAGE")
                .font(.caption2.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.2))
                .foregroundStyle(.orange)
                .clipShape(Capsule())
        }
    }
}
