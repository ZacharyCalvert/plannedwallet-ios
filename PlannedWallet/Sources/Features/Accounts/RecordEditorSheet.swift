import SwiftUI

struct RecordEditorSheet: View {
    enum Mode {
        case create
        case edit(CheckingRecordDTO)
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SessionStore

    let account: AccountDTO
    let mode: Mode
    let categories: [CategoryDTO]
    let onSaved: (CheckingRecordDTO) -> Void
    let onDeleted: (String) -> Void

    @State private var isExpense: Bool = true
    @State private var amountText: String = ""
    @State private var entityText: String = ""
    @State private var selectedCategoryID: String = ""
    @State private var dateSent: Date = Date()
    @State private var isCleared: Bool = false
    @State private var dateCleared: Date = Date()
    @State private var descriptionText: String = ""
    @State private var skipBudgetLedger: Bool = false

    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String = ""

    private var existingRecord: CheckingRecordDTO? {
        if case .edit(let record) = mode { return record }
        return nil
    }

    private var isReconciledReadOnly: Bool {
        existingRecord?.isReconciled == true
    }

    private var matchingLedgerBudgets: [BudgetDTO] {
        guard existingRecord == nil, isExpense else { return [] }
        let signedValue = -(Formatters.parsePositiveAmount(amountText) ?? 1.0)
        return BudgetCalculations.findMatchingLedgerBudgets(
            budgets: store.budgets,
            accountID: account.id,
            recordValue: signedValue,
            dateSent: Formatters.isoString(from: dateSent),
            categoryID: selectedCategoryID.isEmpty ? nil : selectedCategoryID
        )
    }

    private var navTitle: String {
        if isReconciledReadOnly { return "Reconciled Record" }
        return existingRecord == nil ? "New Record" : "Edit Record"
    }

    var body: some View {
        NavigationStack {
            Form {
                if isReconciledReadOnly {
                    Section {
                        Label(
                            "This record is part of a completed reconciliation report and is read-only.",
                            systemImage: "lock.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }

                Section("Transaction") {
                    Picker("Type", selection: $isExpense) {
                        Text("Expense (-)").tag(true)
                        Text("Deposit (+)").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .disabled(isReconciledReadOnly)

                    HStack {
                        Text(isExpense ? "-$" : "+$")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isExpense ? .red : .green)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .disabled(isReconciledReadOnly)
                    }

                    TextField("Merchant / Recipient", text: $entityText)
                        .textInputAutocapitalization(.words)
                        .disabled(isReconciledReadOnly)

                    Picker("Category", selection: $selectedCategoryID) {
                        Text("None").tag("")
                        ForEach(categories) { category in
                            Text(category.name).tag(category.id)
                        }
                    }
                    .disabled(isReconciledReadOnly)
                }

                Section("Dates") {
                    DatePicker(
                        "Date Sent",
                        selection: $dateSent,
                        displayedComponents: .date
                    )
                    .disabled(isReconciledReadOnly)

                    Toggle("Cleared", isOn: $isCleared)
                        .disabled(isReconciledReadOnly)

                    if isCleared {
                        DatePicker(
                            "Date Cleared",
                            selection: $dateCleared,
                            displayedComponents: .date
                        )
                        .disabled(isReconciledReadOnly)
                    }
                }

                Section("Notes") {
                    TextField("Optional memo or description", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...4)
                        .disabled(isReconciledReadOnly)
                }

                if !matchingLedgerBudgets.isEmpty {
                    Section("Budget Ledger") {
                        Toggle(isOn: $skipBudgetLedger) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Skip ledger")
                                Text("Applies to: \(matchingLedgerBudgets.map(\.name).joined(separator: ", "))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if let existingRecord, !existingRecord.isReconciled {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Spacer()
                                Label("Delete Record", systemImage: "trash")
                                Spacer()
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isReconciledReadOnly ? "Done" : "Cancel") {
                        dismiss()
                    }
                }
                if !isReconciledReadOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await saveRecord() }
                        } label: {
                            if isSaving {
                                ProgressView()
                            } else {
                                Text("Save")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .confirmationDialog(
                "Delete this record?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Record", role: .destructive) {
                    Task { await deleteRecord() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes the transaction from \(account.name).")
            }
            .onAppear {
                populateInitialFields()
            }
        }
    }

    private func populateInitialFields() {
        guard let record = existingRecord else { return }
        isExpense = record.value < 0
        amountText = String(format: "%.2f", abs(record.value))
        entityText = record.entity
        selectedCategoryID = record.categoryID ?? ""
        dateSent = LedgerCalculations.dateFromISO(record.dateSent) ?? Date()
        if let cleared = record.dateCleared, !cleared.isEmpty {
            isCleared = true
            dateCleared = LedgerCalculations.dateFromISO(cleared) ?? dateSent
        } else {
            isCleared = false
            dateCleared = dateSent
        }
        descriptionText = record.description
    }

    private func saveRecord() async {
        guard store.isSignedIn else {
            errorMessage = "Your session expired. Please sign in again."
            return
        }
        guard let parsed = Formatters.parsePositiveAmount(amountText) else {
            errorMessage = "Enter a valid positive amount."
            return
        }
        let merchant = entityText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merchant.isEmpty else {
            errorMessage = "Enter a merchant or recipient name."
            return
        }
        let notes = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes.count <= 500 else {
            errorMessage = "Description must be 500 characters or fewer."
            return
        }

        let signedValue = isExpense ? -parsed : parsed
        let payload = CheckingRecordWriteRequest(
            value: signedValue,
            dateSent: Formatters.isoString(from: dateSent),
            dateCleared: isCleared ? Formatters.isoString(from: dateCleared) : nil,
            categoryID: selectedCategoryID.isEmpty ? nil : selectedCategoryID,
            entity: merchant,
            description: notes
        )

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            let saved: CheckingRecordDTO
            if let existingRecord {
                saved = try await APIClient.shared.updateCheckingRecord(
                    token: store.standardToken,
                    accountID: account.id,
                    recordID: existingRecord.id,
                    payload: payload
                )
            } else {
                saved = try await APIClient.shared.createCheckingRecord(
                    token: store.standardToken,
                    accountID: account.id,
                    payload: payload
                )
                if !skipBudgetLedger && !matchingLedgerBudgets.isEmpty {
                    let entryPayload = BudgetLedgerEntryWriteRequest(
                        sourceAccountID: account.id,
                        categoryID: payload.categoryID,
                        amount: payload.value,
                        entryDate: payload.dateSent,
                        entity: payload.entity,
                        description: payload.description
                    )
                    for budget in matchingLedgerBudgets {
                        _ = try? await APIClient.shared.createBudgetLedgerEntry(
                            token: store.standardToken,
                            budgetID: budget.id,
                            payload: entryPayload
                        )
                    }
                }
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

    private func deleteRecord() async {
        guard let existingRecord, store.isSignedIn else { return }
        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            try await APIClient.shared.deleteCheckingRecord(
                token: store.standardToken,
                accountID: account.id,
                recordID: existingRecord.id
            )
            store.recordActivityAndMaybeRefresh()
            onDeleted(existingRecord.id)
            dismiss()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
