import SwiftUI
import WidgetKit

struct QuickAddFormView: View {
    @EnvironmentObject private var store: SessionStore
    let preselectedAccountID: String?
    let focusTrigger: Int

    @FocusState private var focusedField: Field?
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var selectedAccountID: String = ""
    @State private var selectedCategoryID: String = ""
    @State private var dateSent: Date = Date()
    @State private var isExpense: Bool = true
    @State private var showMoreOptions: Bool = false
    @State private var recentMerchants: [String] = []

    @State private var loadingTargets = false
    @State private var submitting = false
    @State private var statusBanner = ""
    @State private var errorMessage = ""

    private enum Field {
        case amount
        case merchant
    }

    private var accounts: [MobileAccountSummary] {
        store.widgetTargets.accounts
    }

    private var categories: [MobileCategorySummary] {
        store.widgetTargets.categories
    }

    private var filteredMerchantSuggestions: [String] {
        let query = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return Array(recentMerchants.prefix(6))
        }
        return recentMerchants
            .filter { $0.localizedCaseInsensitiveContains(query) && $0.caseInsensitiveCompare(query) != .orderedSame }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        Form {
            if !store.readOnlyBanner.isEmpty {
                Section {
                    Label(store.readOnlyBanner, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if !store.widgetNotice.isEmpty {
                Section {
                    Text(store.widgetNotice)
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

            if !statusBanner.isEmpty {
                Section {
                    Label(statusBanner, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                }
            }

            if !store.isWidgetEnrolled {
                Section("Widget Not Linked") {
                    Text("Sign in once in the Account tab to enroll this iPhone's 6-month hardware-locked widget token.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if loadingTargets && accounts.isEmpty {
                Section {
                    ProgressView("Loading credit cards & accounts...")
                }
            } else if accounts.isEmpty {
                Section("No Eligible Accounts") {
                    Text("Create a Credit Card, Checking, or Savings account on Planned Wallet, then tap Refresh below.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Refresh Accounts") {
                        Task { await refreshTargets() }
                    }
                }
            } else {
                purchaseEntrySections
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
        .task {
            recentMerchants = WidgetDataStore.loadRecentMerchants()
            applyInitialSelection(preferredID: preselectedAccountID)
            await refreshTargets()
            if focusTrigger > 0 {
                focusedField = .amount
            }
        }
        .onChange(of: preselectedAccountID) { _, nextID in
            applyInitialSelection(preferredID: nextID)
        }
        .onChange(of: focusTrigger) { _, _ in
            dateSent = Date()
            isExpense = true
            applyInitialSelection(preferredID: preselectedAccountID)
            focusedField = .amount
        }
    }

    @ViewBuilder
    private var purchaseEntrySections: some View {
        Section {
            HStack {
                Text(isExpense ? "-$" : "+$")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(isExpense ? .red : .green)
                TextField("0.00", text: $amountText)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: .amount)
                    .font(.title3.weight(.semibold).monospacedDigit())
            }

            TextField("Merchant (e.g. Fuel Station, Corner Grocery)", text: $merchant)
                .focused($focusedField, equals: .merchant)
                .textInputAutocapitalization(.words)

            if !filteredMerchantSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(filteredMerchantSuggestions, id: \.self) { name in
                            Button(name) {
                                merchant = name
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Picker("Account", selection: $selectedAccountID) {
                ForEach(accounts) { acc in
                    Text("\(acc.name) (\(acc.type.capitalized))").tag(acc.id)
                }
            }

            Picker("Category", selection: $selectedCategoryID) {
                Text("Uncategorized").tag("")
                ForEach(categories) { cat in
                    Text(cat.name).tag(cat.id)
                }
            }
        } footer: {
            Text("Dated today (\(Formatters.displayDate(fromISO: Formatters.isoString(from: dateSent)))), uncleared.")
        }

        Section {
            Button {
                Task { await submitExpense() }
            } label: {
                HStack {
                    Spacer()
                    Text(submitting ? "Submitting..." : (isExpense ? "Submit Expense" : "Submit Deposit"))
                        .fontWeight(.semibold)
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                submitting
                || selectedAccountID.isEmpty
                || Formatters.parsePositiveAmount(amountText) == nil
                || merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
        }

        Section {
            DisclosureGroup("More options (Date / Deposit)", isExpanded: $showMoreOptions) {
                DatePicker("Date", selection: $dateSent, displayedComponents: .date)
                Picker("Type", selection: $isExpense) {
                    Text("Expense / Charge (-)").tag(true)
                    Text("Payment / Deposit (+)").tag(false)
                }
                .pickerStyle(.segmented)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } footer: {
            Text("Submitted securely to \(AppConfig.targetHost).")
        }
    }

    private func refreshTargets() async {
        loadingTargets = true
        defer { loadingTargets = false }
        _ = await store.refreshWidgetTargets()
        applyInitialSelection(preferredID: preselectedAccountID)
    }

    private func applyInitialSelection(preferredID: String?) {
        if let preferredID, accounts.contains(where: { $0.id == preferredID }) {
            selectedAccountID = preferredID
        } else if selectedAccountID.isEmpty || !accounts.contains(where: { $0.id == selectedAccountID }) {
            selectedAccountID = accounts.first?.id ?? ""
        }
    }

    private func submitExpense() async {
        guard let rawAbs = Formatters.parsePositiveAmount(amountText) else {
            errorMessage = "Enter a valid amount greater than zero."
            return
        }
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else {
            errorMessage = "Merchant / Payee is required."
            return
        }
        guard let active = KeychainStore.readActiveMobileWidgetToken() else {
            errorMessage = APIError.missingMobileToken.localizedDescription
            store.syncWidgetEnrollmentFromKeychain()
            return
        }

        submitting = true
        errorMessage = ""
        statusBanner = ""
        defer { submitting = false }

        let signed = isExpense ? -rawAbs : rawAbs
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        let payload = MobileRecordCreateRequest(
            value: signed,
            dateSent: Formatters.isoString(from: dateSent),
            entity: cleanMerchant,
            categoryID: selectedCategoryID.isEmpty ? nil : selectedCategoryID
        )

        do {
            let res = try await APIClient.shared.createMobileRecord(
                mobileToken: active.token,
                mobileIdentifier: deviceID,
                accountID: selectedAccountID,
                payload: payload,
                isWidget: false
            )
            WidgetDataStore.recordRecentMerchant(cleanMerchant)
            recentMerchants = WidgetDataStore.loadRecentMerchants()

            let accName = accounts.first(where: { $0.id == res.accountID })?.name ?? "Account"
            let summary = "\(Formatters.currency(signed)) at \(cleanMerchant) (\(accName))"
            WidgetDataStore.saveLastStatus(summary)
            WidgetCenter.shared.reloadAllTimelines()

            statusBanner = "Saved \(summary)"
            amountText = ""
            merchant = ""
            dateSent = Date()
            isExpense = true
            focusedField = .amount
        } catch let err as APIError {
            if case .tokenRevoked = err {
                store.clearWidgetEnrollment()
            } else {
                store.handleGlobalAPIError(err)
            }
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
