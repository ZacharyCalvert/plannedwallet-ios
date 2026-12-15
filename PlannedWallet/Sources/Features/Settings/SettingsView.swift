import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SessionStore

    @State private var showUnlinkConfirm = false
    @State private var actionNotice = ""
    @State private var actionError = ""
    @State private var busy = false

    var body: some View {
        List {
            if !actionNotice.isEmpty {
                Section {
                    Label(actionNotice, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if !actionError.isEmpty {
                Section {
                    Text(actionError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            widgetStatusSection
            accountSessionSection
            securityInfoSection
        }
        .alert("Unlink Widget on This iPhone?", isPresented: $showUnlinkConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Unlink Widget", role: .destructive) {
                store.clearWidgetEnrollment()
                actionNotice = "Removed the 6-month widget token from this iPhone."
            }
        } message: {
            Text("This deletes the device-bound widget token and cached card list from this iPhone. You can re-link anytime by signing in.")
        }
    }

    private var widgetStatusSection: some View {
        Section("Widget Details") {
            HStack {
                Text("Status")
                Spacer()
                Text(store.isWidgetEnrolled ? "Logged In" : "Not Linked")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(store.isWidgetEnrolled ? .green : .orange)
            }
            if !store.widgetUsername.isEmpty {
                LabeledContent("Linked User", value: store.widgetUsername)
            }
            if !store.widgetTokenExpiresAt.isEmpty {
                LabeledContent("Expires", value: Formatters.displayDate(fromISO: store.widgetTokenExpiresAt))
            }
            LabeledContent("Synced Cards / Accounts", value: "\(store.widgetTargets.accounts.count)")
            if AppConfig.targetHost.caseInsensitiveCompare(AppConfig.defaultHost) != .orderedSame {
                LabeledContent("Server", value: AppConfig.targetHost)
            }

            if !store.widgetNotice.isEmpty {
                Text(store.widgetNotice)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            if store.isWidgetEnrolled {
                Button("Refresh Cards & Categories") {
                    Task {
                        busy = true
                        actionNotice = ""
                        actionError = ""
                        defer { busy = false }
                        if let err = await store.refreshWidgetTargets() {
                            actionError = err
                        } else {
                            actionNotice = "Synced \(store.widgetTargets.accounts.count) account(s) for quick entry."
                        }
                    }
                }
                .disabled(busy)

                Button("Unlink Widget on This iPhone", role: .destructive) {
                    showUnlinkConfirm = true
                }
                .disabled(busy)
            }
        }
    }

    private var accountSessionSection: some View {
        Section("Account Details") {
            if store.isSignedIn {
                HStack {
                    Text(store.username)
                        .font(.headline)
                    Spacer()
                    tierBadge
                }

                LabeledContent("Session Remaining", value: "\(store.remainingSessionMinutes) min")

                if let billing = store.billingStatus {
                    LabeledContent("Plan Status", value: formattedBillingSummary(billing))
                    if let endDate = billing.currentPeriodEnd, !endDate.isEmpty {
                        LabeledContent(
                            billing.cancelAtPeriodEnd ? "Premium Ends" : "Current Period End",
                            value: Formatters.displayDate(fromISO: endDate)
                        )
                    }
                }

                Button("Re-Enroll 6-Month Widget Token") {
                    Task {
                        busy = true
                        actionNotice = ""
                        actionError = ""
                        defer { busy = false }
                        if let err = await store.enrollMobileWidgetToken() {
                            actionError = err
                        } else {
                            actionNotice = "Enrolled fresh 6-month widget token."
                        }
                    }
                }
                .disabled(busy)

                Button("Sign Out (Keep Widget)") {
                    store.signOutStandardSession()
                    actionNotice = "Signed out of 15-minute session. Widget remains active when iPhone is unlocked."
                }

                Button("Sign Out & Unlink Everything", role: .destructive) {
                    store.signOutAll()
                }
            } else {
                Text("Your 15-minute full session is signed out. Quick Expense continues to work via your device-linked token.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button("Sign In (Username + Password + MFA)") {
                    store.activeSheet = .signIn
                }
            }
        }
    }

    private var securityInfoSection: some View {
        Section("Privacy & Security") {
            Label("Device must be unlocked for Widget use.", systemImage: "lock.shield.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Label("The Widget may submit new expense records, but not edit or view account activity.  Visit www.plannedwallet.com for full access.", systemImage: "eye.slash.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Label("Accounts authenticate with username, password, and MFA.", systemImage: "person.badge.shield.checkmark.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var tierBadge: some View {
        Text(store.isSubscriber ? "PREMIUM" : "BASIC")
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(store.isSubscriber ? Color.yellow.opacity(0.25) : Color.green.opacity(0.2))
            .foregroundStyle(store.isSubscriber ? Color.orange : Color.green)
            .clipShape(Capsule())
    }

    private func formattedBillingSummary(_ billing: BillingStatusResponse) -> String {
        if billing.sessionDowngraded == true {
            return "Basic (Session Downgraded)"
        }
        if !billing.isSubscriber {
            return "Basic (Free)"
        }
        if let interval = billing.billingInterval, !interval.isEmpty {
            let suffix = billing.cancelAtPeriodEnd ? " (Canceling)" : ""
            return "Premium (\(interval.capitalized))\(suffix)"
        }
        return "Premium (Active)"
    }
}
