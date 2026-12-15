import Foundation

extension APIClient {
    // MARK: - Accounts & Categories

    func fetchAccounts(token: String) async throws -> [AccountDTO] {
        try await request(method: "GET", path: "/api/v1/accounts", token: token)
    }

    func fetchCategories(token: String) async throws -> [CategoryDTO] {
        try await request(method: "GET", path: "/api/v1/categories", token: token)
    }

    // MARK: - Checking / Savings / Credit Card Records

    func fetchCheckingRecords(token: String, accountID: String) async throws -> [CheckingRecordDTO] {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/records",
            token: token
        )
    }

    func createCheckingRecord(
        token: String,
        accountID: String,
        payload: CheckingRecordWriteRequest
    ) async throws -> CheckingRecordDTO {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "POST",
            path: "/api/v1/accounts/\(encoded)/records",
            token: token,
            body: payload
        )
    }

    func updateCheckingRecord(
        token: String,
        accountID: String,
        recordID: String,
        payload: CheckingRecordWriteRequest
    ) async throws -> CheckingRecordDTO {
        let encodedAccount = AppConfig.encodePathSegment(accountID)
        let encodedRecord = AppConfig.encodePathSegment(recordID)
        return try await request(
            method: "PUT",
            path: "/api/v1/accounts/\(encodedAccount)/records/\(encodedRecord)",
            token: token,
            body: payload
        )
    }

    func deleteCheckingRecord(
        token: String,
        accountID: String,
        recordID: String
    ) async throws {
        let encodedAccount = AppConfig.encodePathSegment(accountID)
        let encodedRecord = AppConfig.encodePathSegment(recordID)
        let _: EmptyResponse = try await request(
            method: "DELETE",
            path: "/api/v1/accounts/\(encodedAccount)/records/\(encodedRecord)",
            token: token
        )
    }

    func fetchAccountCategorySummary(
        token: String,
        accountID: String
    ) async throws -> AccountCategorySummaryDTO {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/records/categories",
            token: token
        )
    }

    // MARK: - Snapshots, Cash Flows, Assets & Loans

    func fetchAccountSnapshots(
        token: String,
        accountID: String
    ) async throws -> [AccountSnapshotDTO] {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/snapshots",
            token: token
        )
    }

    func fetchAccountSnapshotFlows(
        token: String,
        accountID: String
    ) async throws -> [AccountSnapshotFlowDTO] {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/flows",
            token: token
        )
    }

    func fetchAssetAccountSummary(
        token: String,
        accountID: String
    ) async throws -> AssetAccountSummaryDTO {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/stores/summary",
            token: token
        )
    }

    func fetchAssetAccountTrend(
        token: String,
        accountID: String
    ) async throws -> [AssetAccountTrendPointDTO] {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/stores/trend",
            token: token
        )
    }

    func fetchLoanRecords(
        token: String,
        accountID: String
    ) async throws -> [LoanRecordDTO] {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/accounts/\(encoded)/loan-records",
            token: token
        )
    }

    // MARK: - Perspectives

    func fetchPerspectives(token: String) async throws -> [PerspectiveDTO] {
        try await request(method: "GET", path: "/api/v1/perspectives", token: token)
    }

    func fetchPerspectiveView(
        token: String,
        perspectiveID: String
    ) async throws -> PerspectiveViewDTO {
        let encoded = AppConfig.encodePathSegment(perspectiveID)
        return try await request(
            method: "GET",
            path: "/api/v1/perspectives/\(encoded)/view",
            token: token
        )
    }

    func updatePerspectiveSettings(
        token: String,
        perspectiveID: String,
        payload: PerspectiveSettingsInput
    ) async throws -> PerspectiveSettingsDTO {
        let encoded = AppConfig.encodePathSegment(perspectiveID)
        return try await request(
            method: "PUT",
            path: "/api/v1/perspectives/\(encoded)/settings",
            token: token,
            body: payload
        )
    }
}
