import SwiftUI

struct IncomeEditorSheet: View {
    enum Mode {
        case create
        case edit(RecurringTransactionDTO)
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SessionStore

    let mode: Mode
    let accounts: [AccountDTO]
    let categories: [CategoryDTO]
    let onSaved: (RecurringTransactionDTO) -> Void
    let onDeleted: (String) -> Void

    @State private var amountText: String = ""
    @State private var nameText: String = ""
    @State private var entityText: String = ""
    @State private var frequency: RecurringFrequencyOption = .monthly
    @State private var interval: Int = 1
    @State private var selectedAccountID: String = ""
    @State private var selectedCategoryID: String = ""
    @State private var hasLastReceived: Bool = false
    @State private var lastReceivedDate: Date = Date()
    @State private var reminder: Bool = true
    @State private var notifyDaysText: String = "7"
    @State private var descriptionText: String = ""

    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String = ""

    private var existing: RecurringTransactionDTO? {
        if case .edit(let item) = mode { return item }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Income Source") {
                    HStack {
                        Text("+$")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.green)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }

                    TextField("Payer / Source (e.g., Employer Payroll)", text: $entityText)
                        .textInputAutocapitalization(.words)

                    TextField("Short Label (Optional, max 19 chars)", text: $nameText)
                        .textInputAutocapitalization(.words)
                        .onChange(of: nameText) { _, next in
                            if next.count > 19 {
                                nameText = String(next.prefix(19))
                            }
                        }
                }

                Section("Schedule") {
                    Picker("Frequency", selection: $frequency) {
                        ForEach(RecurringFrequencyOption.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .onChange(of: frequency) { oldFreq, newFreq in
                        let prevDefault = String(oldFreq.defaultNotifyDays)
                        if reminder && (notifyDaysText.trimmingCharacters(in: .whitespaces).isEmpty || notifyDaysText == prevDefault) {
                            notifyDaysText = String(newFreq.defaultNotifyDays)
                        }
                    }

                    Stepper("Repeat every \(interval) \(frequencyUnit)", value: $interval, in: 1...52)

                    Toggle("Track Last Received Date", isOn: $hasLastReceived)
                    if hasLastReceived {
                        DatePicker("Last Received", selection: $lastReceivedDate, displayedComponents: .date)
                    }
                }

                Section("Deposit & Reminders") {
                    Picker("Deposit Account", selection: $selectedAccountID) {
                        Text("None").tag("")
                        ForEach(accounts) { acc in
                            Text(acc.name).tag(acc.id)
                        }
                    }

                    Picker("Category", selection: $selectedCategoryID) {
                        Text("None").tag("")
                        ForEach(categories) { cat in
                            Text(cat.name).tag(cat.id)
                        }
                    }

                    Toggle("Reminder", isOn: $reminder)
                    if reminder {
                        HStack {
                            Text("Notify days in advance")
                            Spacer()
                            TextField("1-90", text: $notifyDaysText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }

                    TextField("Optional notes", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...4)
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if existing != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Spacer()
                                Label("Delete Income", systemImage: "trash")
                                Spacer()
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Income" : "Edit Income")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveIncome() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(isSaving)
                }
            }
            .confirmationDialog(
                "Delete this recurring income?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Income", role: .destructive) {
                    Task { await deleteIncome() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the recurring income schedule without deleting past account records.")
            }
            .onAppear { populateFields() }
        }
    }

    private var frequencyUnit: String {
        switch frequency {
        case .weekly: return interval == 1 ? "week" : "weeks"
        case .biMonthly: return interval == 1 ? "bi-month" : "bi-months"
        case .monthly: return interval == 1 ? "month" : "months"
        case .yearly: return interval == 1 ? "year" : "years"
        }
    }

    private func populateFields() {
        guard let item = existing else { return }
        amountText = String(format: "%.2f", abs(item.amount))
        nameText = item.name
        entityText = item.entity
        frequency = RecurringFrequencyOption(rawValue: item.frequency.lowercased()) ?? .monthly
        interval = max(1, item.interval)
        selectedAccountID = item.accountID ?? ""
        selectedCategoryID = item.categoryID ?? ""
        if let last = item.lastDateApplied, !last.isEmpty {
            hasLastReceived = true
            lastReceivedDate = LedgerCalculations.dateFromISO(last) ?? Date()
        }
        reminder = item.reminder
        if let days = item.notifyDays {
            notifyDaysText = String(days)
        } else {
            notifyDaysText = String(frequency.defaultNotifyDays)
        }
        descriptionText = item.description
    }

    private func saveIncome() async {
        guard store.isSignedIn else {
            errorMessage = "Your session expired. Please sign in again."
            return
        }
        guard let parsedAmount = Formatters.parsePositiveAmount(amountText) else {
            errorMessage = "Enter a valid positive income amount."
            return
        }
        let payer = entityText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payer.isEmpty else {
            errorMessage = "Enter a payer or income source."
            return
        }

        var resolvedNotifyDays: Int? = nil
        if reminder {
            let trimmed = notifyDaysText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                guard let days = Int(trimmed), (1...90).contains(days) else {
                    errorMessage = "Notify days must be between 1 and 90."
                    return
                }
                resolvedNotifyDays = days
            }
        }

        let payload = RecurringTransactionWriteRequest(
            accountID: selectedAccountID.isEmpty ? nil : selectedAccountID,
            transferAccountID: nil,
            categoryID: selectedCategoryID.isEmpty ? nil : selectedCategoryID,
            amount: parsedAmount,
            lastDateApplied: hasLastReceived ? Formatters.isoString(from: lastReceivedDate) : nil,
            frequency: frequency.rawValue,
            interval: interval,
            schedule: existing?.schedule,
            name: nameText.trimmingCharacters(in: .whitespacesAndNewlines),
            entity: payer,
            description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
            reminder: reminder,
            notifyDays: resolvedNotifyDays,
            earmark: false
        )

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            let saved: RecurringTransactionDTO
            if let existing {
                saved = try await APIClient.shared.updateRecurringTransaction(
                    token: store.standardToken,
                    recurringID: existing.id,
                    payload: payload
                )
            } else {
                saved = try await APIClient.shared.createRecurringTransaction(
                    token: store.standardToken,
                    payload: payload
                )
            }
            store.recordActivityAndMaybeRefresh()
            onSaved(saved)
            dismiss()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteIncome() async {
        guard let existing, store.isSignedIn else { return }
        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            try await APIClient.shared.deleteRecurringTransaction(
                token: store.standardToken,
                recurringID: existing.id
            )
            store.recordActivityAndMaybeRefresh()
            onDeleted(existing.id)
            dismiss()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
