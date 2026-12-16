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
    @State private var accountVendors: [MobileVendorSummary] = []

    @State private var loadingTargets = false
    @State private var flushingQueue = false
    @State private var submitting = false
    @State private var statusBanner = ""
    @State private var queuedBanner = ""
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

    private var filteredVendorSuggestions: [MobileVendorSummary] {
        Formatters.matchVendors(accountVendors, query: merchant, limit: 6)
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

            if store.pendingQuickAddCount > 0 {
                Section {
                    HStack(alignment: .center, spacing: 10) {
                        Label {
                            let noun = store.pendingQuickAddCount == 1 ? "record" : "records"
                            Text("\(store.pendingQuickAddCount) queued \(noun) waiting for US network access.")
                                .font(.footnote)
                        } icon: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .foregroundStyle(.orange)

                        Spacer()

                        Button(flushingQueue ? "Sending..." : "Retry") {
                            Task { await retryQueuedSubmissions() }
                        }
                        .font(.footnote.weight(.semibold))
                        .disabled(flushingQueue)
                    }
                }
            }

            if !store.pendingQueueBanner.isEmpty {
                Section {
                    Label(store.pendingQueueBanner, systemImage: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.footnote.weight(.medium))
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

            if !queuedBanner.isEmpty {
                Section {
                    Label(queuedBanner, systemImage: "wifi.slash")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.orange)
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
            applyInitialSelection(preferredID: preselectedAccountID)
            loadCachedVendors(for: selectedAccountID)
            _ = await store.flushPendingQuickAddSubmissions()
            await refreshTargets()
            await loadVendors(for: selectedAccountID)
            if focusTrigger > 0 {
                focusedField = .amount
            }
        }
        .onChange(of: preselectedAccountID) { _, nextID in
            applyInitialSelection(preferredID: nextID)
        }
        .onChange(of: selectedAccountID) { _, nextID in
            loadCachedVendors(for: nextID)
            Task { await loadVendors(for: nextID) }
        }
        .onChange(of: focusTrigger) { _, _ in
            dateSent = Date()
            isExpense = true
            applyInitialSelection(preferredID: preselectedAccountID)
            loadCachedVendors(for: selectedAccountID)
            focusedField = .amount
            Task {
                _ = await store.flushPendingQuickAddSubmissions()
                await loadVendors(for: selectedAccountID)
            }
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

            if !filteredVendorSuggestions.isEmpty {
                vendorDropdownView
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

    private var vendorDropdownView: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(filteredVendorSuggestions.enumerated()), id: \.element.id) { index, vendor in
                Button {
                    selectVendorSuggestion(vendor)
                } label: {
                    HStack(spacing: 8) {
                        Text(vendor.entity)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Text(categoryName(for: vendor.categoryID))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if index < filteredVendorSuggestions.count - 1 {
                    Divider()
                }
            }
        }
    }

    private func categoryName(for categoryID: String?) -> String {
        guard let categoryID, !categoryID.isEmpty,
              let match = categories.first(where: { $0.id == categoryID }) else {
            return "Uncategorized"
        }
        return match.name
    }

    private func selectVendorSuggestion(_ vendor: MobileVendorSummary) {
        merchant = vendor.entity
        if let catID = vendor.categoryID,
           !catID.isEmpty,
           categories.contains(where: { $0.id == catID }) {
            selectedCategoryID = catID
        } else {
            selectedCategoryID = ""
        }
    }

    private func loadCachedVendors(for accountID: String) {
        accountVendors = WidgetDataStore.loadVendors(forAccountID: accountID)
    }

    private func loadVendors(for accountID: String) async {
        guard !accountID.isEmpty else {
            accountVendors = []
            return
        }
        let fetched = await store.refreshAccountVendors(accountID: accountID)
        if selectedAccountID == accountID {
            accountVendors = fetched
        }
    }

    private func retryQueuedSubmissions() async {
        flushingQueue = true
        defer { flushingQueue = false }
        let result = await store.flushPendingQuickAddSubmissions()
        if result.sentCount > 0 && result.remainingCount == 0 {
            queuedBanner = ""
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
        queuedBanner = ""
        store.pendingQueueBanner = ""
        defer { submitting = false }

        let signed = isExpense ? -rawAbs : rawAbs
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        let categoryID = selectedCategoryID.isEmpty ? nil : selectedCategoryID
        let payload = MobileRecordCreateRequest(
            value: signed,
            dateSent: Formatters.isoString(from: dateSent),
            entity: cleanMerchant,
            categoryID: categoryID
        )
        let accID = selectedAccountID
        let accName = accounts.first(where: { $0.id == accID })?.name ?? "Account"
        let summary = "\(Formatters.currency(signed)) at \(cleanMerchant) (\(accName))"

        do {
            _ = try await APIClient.shared.createMobileRecord(
                mobileToken: active.token,
                mobileIdentifier: deviceID,
                accountID: accID,
                payload: payload,
                isWidget: false
            )
            WidgetDataStore.recordRecentMerchant(cleanMerchant)
            WidgetDataStore.upsertCachedVendor(
                MobileVendorSummary(entity: cleanMerchant, categoryID: categoryID),
                forAccountID: accID
            )
            loadCachedVendors(for: accID)

            WidgetDataStore.saveLastStatus(summary)
            WidgetCenter.shared.reloadAllTimelines()

            statusBanner = "Saved \(summary)"
            resetFormAfterSubmission()
        } catch {
            if APIClient.isQueueableNetworkError(error) {
                let queued = QueuedMobileSubmission(
                    accountID: accID,
                    accountName: accName,
                    payload: payload
                )
                await MobileSubmissionQueue.shared.enqueue(queued)
                store.syncPendingQuickAddCount()
                loadCachedVendors(for: accID)
                queuedBanner = "Queued \(summary). This record will be sent automatically when network access on US networks is restored."
                resetFormAfterSubmission()
                return
            }

            if let err = error as? APIError {
                if case .tokenRevoked = err {
                    store.clearWidgetEnrollment()
                } else {
                    store.handleGlobalAPIError(err)
                }
                errorMessage = err.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resetFormAfterSubmission() {
        amountText = ""
        merchant = ""
        dateSent = Date()
        isExpense = true
        focusedField = .amount
    }
}
