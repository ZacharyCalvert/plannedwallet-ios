import SwiftUI

struct BudgetLedgerEntrySheet: View {
    enum Mode {
        case create
        case edit(BudgetLedgerEntryDTO)
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SessionStore

    let budget: BudgetDTO
    let mode: Mode
    let accounts: [AccountDTO]
    let categories: [CategoryDTO]
    let onSaved: (BudgetLedgerEntryDTO) -> Void
    let onDeleted: (String) -> Void

    @State private var isExpense: Bool = true
    @State private var amountText: String = ""
    @State private var entityText: String = ""
    @State private var entryDate: Date = Date()
    @State private var selectedAccountID: String = ""
    @State private var selectedCategoryID: String = ""
    @State private var descriptionText: String = ""

    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String = ""

    private var existingEntry: BudgetLedgerEntryDTO? {
        if case .edit(let entry) = mode { return entry }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Entry") {
                    Picker("Type", selection: $isExpense) {
                        Text("Expense (-)").tag(true)
                        Text("Credit / Refund (+)").tag(false)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text(isExpense ? "-$" : "+$")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isExpense ? .red : .green)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }

                    TextField("Merchant / Label", text: $entityText)
                        .textInputAutocapitalization(.words)

                    DatePicker("Date", selection: $entryDate, displayedComponents: .date)
                }

                Section("Classification") {
                    Picker("Source Account", selection: $selectedAccountID) {
                        Text("Standalone").tag("")
                        ForEach(accounts) { acc in
                            Text(acc.name).tag(acc.id)
                        }
                    }

                    Picker("Category", selection: $selectedCategoryID) {
                        Text("Uncategorized").tag("")
                        ForEach(categories) { cat in
                            Text(cat.name).tag(cat.id)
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

                if existingEntry != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Spacer()
                                Label("Delete Entry", systemImage: "trash")
                                Spacer()
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle(existingEntry == nil ? "New Ledger Entry" : "Edit Ledger Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveEntry() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                    }
                    .disabled(isSaving)
                }
            }
            .confirmationDialog(
                "Delete this budget entry?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Entry", role: .destructive) {
                    Task { await deleteEntry() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the entry from \(budget.name) without modifying any bank account records.")
            }
            .onAppear { populateFields() }
        }
    }

    private func populateFields() {
        guard let entry = existingEntry else { return }
        isExpense = entry.amount < 0
        amountText = String(format: "%.2f", abs(entry.amount))
        entityText = entry.entity
        entryDate = LedgerCalculations.dateFromISO(entry.entryDate) ?? Date()
        selectedAccountID = entry.sourceAccountID ?? ""
        selectedCategoryID = entry.categoryID ?? ""
        descriptionText = entry.description
    }

    private func saveEntry() async {
        guard store.isSignedIn else {
            errorMessage = "Your session expired. Please sign in again."
            return
        }
        guard let parsed = Formatters.parsePositiveAmount(amountText) else {
            errorMessage = "Enter a valid positive amount."
            return
        }
        let signed = isExpense ? -parsed : parsed
        let payload = BudgetLedgerEntryWriteRequest(
            sourceAccountID: selectedAccountID.isEmpty ? nil : selectedAccountID,
            categoryID: selectedCategoryID.isEmpty ? nil : selectedCategoryID,
            amount: signed,
            entryDate: Formatters.isoString(from: entryDate),
            entity: entityText.trimmingCharacters(in: .whitespacesAndNewlines),
            description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            let saved: BudgetLedgerEntryDTO
            if let existingEntry {
                saved = try await APIClient.shared.updateBudgetLedgerEntry(
                    token: store.standardToken,
                    budgetID: budget.id,
                    entryID: existingEntry.id,
                    payload: payload
                )
            } else {
                saved = try await APIClient.shared.createBudgetLedgerEntry(
                    token: store.standardToken,
                    budgetID: budget.id,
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

    private func deleteEntry() async {
        guard let existingEntry, store.isSignedIn else { return }
        isSaving = true
        errorMessage = ""
        defer { isSaving = false }

        do {
            try await APIClient.shared.deleteBudgetLedgerEntry(
                token: store.standardToken,
                budgetID: budget.id,
                entryID: existingEntry.id
            )
            store.recordActivityAndMaybeRefresh()
            onDeleted(existingEntry.id)
            dismiss()
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
