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
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.syncWidgetEnrollmentFromKeychain()
                        store.recordActivityAndMaybeRefresh()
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

    private var showPerspectivesTab: Bool {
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
                NavigationStack {
                    AccountsListView()
                        .navigationTitle("Accounts")
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                EnvironmentBadgeView()
                            }
                        }
                }
                .tabItem {
                    Label("Accounts", systemImage: "building.columns.fill")
                }
                .tag(AppTab.accounts)
            }

            if showPerspectivesTab {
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
