import Foundation

extension APIClient {
    // MARK: - Budgets & Budget Ledger Entries

    func fetchBudgets(token: String) async throws -> [BudgetDTO] {
        try await request(method: "GET", path: "/api/v1/budgets", token: token)
    }

    func fetchBudgetLedgerEntries(
        token: String,
        budgetID: String
    ) async throws -> [BudgetLedgerEntryDTO] {
        let encoded = AppConfig.encodePathSegment(budgetID)
        return try await request(
            method: "GET",
            path: "/api/v1/budgets/\(encoded)/entries",
            token: token
        )
    }

    func createBudgetLedgerEntry(
        token: String,
        budgetID: String,
        payload: BudgetLedgerEntryWriteRequest
    ) async throws -> BudgetLedgerEntryDTO {
        let encoded = AppConfig.encodePathSegment(budgetID)
        return try await request(
            method: "POST",
            path: "/api/v1/budgets/\(encoded)/entries",
            token: token,
            body: payload
        )
    }

    func updateBudgetLedgerEntry(
        token: String,
        budgetID: String,
        entryID: String,
        payload: BudgetLedgerEntryWriteRequest
    ) async throws -> BudgetLedgerEntryDTO {
        let encodedBudget = AppConfig.encodePathSegment(budgetID)
        let encodedEntry = AppConfig.encodePathSegment(entryID)
        return try await request(
            method: "PUT",
            path: "/api/v1/budgets/\(encodedBudget)/entries/\(encodedEntry)",
            token: token,
            body: payload
        )
    }

    func deleteBudgetLedgerEntry(
        token: String,
        budgetID: String,
        entryID: String
    ) async throws {
        let encodedBudget = AppConfig.encodePathSegment(budgetID)
        let encodedEntry = AppConfig.encodePathSegment(entryID)
        let _: EmptyResponse = try await request(
            method: "DELETE",
            path: "/api/v1/budgets/\(encodedBudget)/entries/\(encodedEntry)",
            token: token
        )
    }

    // MARK: - Recurring Transactions (Income & Bills)

    func fetchRecurringTransactions(token: String) async throws -> [RecurringTransactionDTO] {
        try await request(method: "GET", path: "/api/v1/recurring-transactions", token: token)
    }

    func createRecurringTransaction(
        token: String,
        payload: RecurringTransactionWriteRequest
    ) async throws -> RecurringTransactionDTO {
        try await request(
            method: "POST",
            path: "/api/v1/recurring-transactions",
            token: token,
            body: payload
        )
    }

    func updateRecurringTransaction(
        token: String,
        recurringID: String,
        payload: RecurringTransactionWriteRequest
    ) async throws -> RecurringTransactionDTO {
        let encoded = AppConfig.encodePathSegment(recurringID)
        return try await request(
            method: "PUT",
            path: "/api/v1/recurring-transactions/\(encoded)",
            token: token,
            body: payload
        )
    }

    func deleteRecurringTransaction(token: String, recurringID: String) async throws {
        let encoded = AppConfig.encodePathSegment(recurringID)
        let _: EmptyResponse = try await request(
            method: "DELETE",
            path: "/api/v1/recurring-transactions/\(encoded)",
            token: token
        )
    }

    func applyRecurringTransaction(
        token: String,
        recurringID: String,
        payload: RecurringTransactionApplyRequest? = nil
    ) async throws -> RecurringTransactionApplyResponse {
        let encoded = AppConfig.encodePathSegment(recurringID)
        return try await request(
            method: "POST",
            path: "/api/v1/recurring-transactions/\(encoded)/apply",
            token: token,
            body: payload
        )
    }
}
