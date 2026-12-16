import Foundation

/// Normalized account types matching backend-api/internal/models/accounts.go.
enum AccountKind: String, CaseIterable, Hashable {
    case checking
    case savings
    case creditCard = "credit card"
    case snapshot
    case asset
    case loan
    case unknown

    init(rawType: String) {
        switch rawType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "checking":
            self = .checking
        case "savings":
            self = .savings
        case "credit card", "credit_card":
            self = .creditCard
        case "snapshot":
            self = .snapshot
        case "asset", "assets":
            self = .asset
        case "loan":
            self = .loan
        default:
            self = .unknown
        }
    }

    var displayName: String {
        switch self {
        case .checking: return "Checking"
        case .savings: return "Savings"
        case .creditCard: return "Credit Card"
        case .snapshot: return "Snapshot"
        case .asset: return "Asset"
        case .loan: return "Loan"
        case .unknown: return "Account"
        }
    }

    var systemImage: String {
        switch self {
        case .checking: return "building.columns.fill"
        case .savings: return "banknote.fill"
        case .creditCard: return "creditcard.fill"
        case .snapshot: return "chart.line.uptrend.xyaxis"
        case .asset: return "shippingbox.fill"
        case .loan: return "doc.text.fill"
        case .unknown: return "folder.fill"
        }
    }

    var isTransactional: Bool {
        switch self {
        case .checking, .savings, .creditCard: return true
        default: return false
        }
    }

    var sortOrder: Int {
        switch self {
        case .checking: return 0
        case .savings: return 1
        case .creditCard: return 2
        case .snapshot: return 3
        case .asset: return 4
        case .loan: return 5
        case .unknown: return 6
        }
    }
}

// MARK: - Accounts, Loans & Categories

struct LoanDetailsDTO: Codable, Hashable {
    let startDate: String
    let originalPrincipal: Double
    let trackingStartDate: String?
    let trackingStartPrincipal: Double?
    let lastPaidDate: String?

    enum CodingKeys: String, CodingKey {
        case startDate = "start_date"
        case originalPrincipal = "original_principal"
        case trackingStartDate = "tracking_start_date"
        case trackingStartPrincipal = "tracking_start_principal"
        case lastPaidDate = "last_paid_date"
    }
}

struct AccountDTO: Codable, Identifiable, Hashable {
    let id: String
    let adminID: String
    let name: String
    let type: String
    let description: String
    let alertOn: String?
    let alertDay: Int?
    let loanDetails: LoanDetailsDTO?
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case adminID = "admin_id"
        case name
        case type
        case description
        case alertOn = "alert_on"
        case alertDay = "alert_day"
        case loanDetails = "loan_details"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var kind: AccountKind {
        AccountKind(rawType: type)
    }
}

struct CategoryDTO: Codable, Identifiable, Hashable {
    let id: String
    let userID: String?
    let name: String
    let isDefault: Bool
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case name
        case isDefault = "is_default"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Checking / Savings / Credit Card Records

struct CheckingRecordDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let categoryID: String?
    let reconcileReportID: String?
    let value: Double
    let dateSent: String
    let dateCleared: String?
    let entity: String
    let description: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case categoryID = "category_id"
        case reconcileReportID = "reconcile_report_id"
        case value
        case dateSent = "date_sent"
        case dateCleared = "date_cleared"
        case entity
        case description
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var isCleared: Bool {
        guard let dateCleared else { return false }
        return !dateCleared.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isReconciled: Bool {
        guard let reconcileReportID else { return false }
        return !reconcileReportID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Strict JSON payload for POST /api/v1/accounts/{accountId}/records and PUT /api/v1/accounts/{accountId}/records/{recordId}.
/// Explicitly encodes `null` for `date_cleared` and `category_id` when nil so clearing them on edit persists properly.
struct CheckingRecordWriteRequest: Encodable {
    let value: Double
    let dateSent: String
    let dateCleared: String?
    let categoryID: String?
    let entity: String
    let description: String

    enum CodingKeys: String, CodingKey {
        case value
        case dateSent = "date_sent"
        case dateCleared = "date_cleared"
        case categoryID = "category_id"
        case entity
        case description
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(value, forKey: .value)
        try container.encode(dateSent, forKey: .dateSent)
        if let dateCleared, !dateCleared.isEmpty {
            try container.encode(dateCleared, forKey: .dateCleared)
        } else {
            try container.encodeNil(forKey: .dateCleared)
        }
        if let categoryID, !categoryID.isEmpty {
            try container.encode(categoryID, forKey: .categoryID)
        } else {
            try container.encodeNil(forKey: .categoryID)
        }
        try container.encode(entity, forKey: .entity)
        try container.encode(description, forKey: .description)
    }
}

struct CategoryExpenseSliceDTO: Codable, Identifiable, Hashable {
    let categoryID: String?
    let categoryName: String
    let totalAmount: Double
    let recordCount: Int

    var id: String {
        categoryID ?? "uncategorized-\(categoryName)"
    }

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
        case totalAmount = "total_amount"
        case recordCount = "record_count"
    }
}

struct AccountCategorySummaryDTO: Codable {
    let accountID: String
    let totalExpenses: Double
    let categories: [CategoryExpenseSliceDTO]

    enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case totalExpenses = "total_expenses"
        case categories
    }
}

// MARK: - Snapshots, Cash Flows, Assets & Loans

struct AccountSnapshotDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let value: Double
    let snapshotDate: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case value
        case snapshotDate = "snapshot_date"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct AccountSnapshotFlowDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let amount: Double
    let flowDate: String
    let description: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case amount
        case flowDate = "flow_date"
        case description
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct AccountAssetDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let assetID: String
    let label: String
    let description: String
    let quantity: Double
    let assetDate: String
    let latestValue: Double
    let latestValueDate: String?
    let totalValue: Double

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case assetID = "asset_id"
        case label
        case description
        case quantity
        case assetDate = "asset_date"
        case latestValue = "latest_value"
        case latestValueDate = "latest_value_date"
        case totalValue = "total_value"
    }
}

struct AssetStoreDetailDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let assetID: String
    let label: String
    let description: String
    let assetLabel: String
    let assetDescription: String
    let latestQuantity: Double
    let latestRecordDate: String?
    let latestValue: Double
    let latestValueDate: String?
    let totalValue: Double

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case assetID = "asset_id"
        case label
        case description
        case assetLabel = "asset_label"
        case assetDescription = "asset_description"
        case latestQuantity = "latest_quantity"
        case latestRecordDate = "latest_record_date"
        case latestValue = "latest_value"
        case latestValueDate = "latest_value_date"
        case totalValue = "total_value"
    }
}

struct AssetAccountSummaryDTO: Codable {
    let accountID: String
    let totalValue: Double
    let assets: [AccountAssetDTO]?
    let stores: [AssetStoreDetailDTO]?

    enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case totalValue = "total_value"
        case assets
        case stores
    }
}

struct AssetAccountTrendPointDTO: Codable, Identifiable, Hashable {
    let date: String
    let totalValue: Double

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date
        case totalValue = "total_value"
    }
}

struct LoanRecordDTO: Codable, Identifiable, Hashable {
    let id: String
    let accountID: String
    let paymentDate: String
    let paymentAmount: Double
    let principalRemaining: Double
    let description: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case paymentDate = "payment_date"
        case paymentAmount = "payment_amount"
        case principalRemaining = "principal_remaining"
        case description
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Perspectives & Recurring Transactions (Read/Review)

struct PerspectiveSettingsDTO: Codable, Hashable {
    let id: String
    let perspectiveID: String
    let showFinancialTrend: Bool
    let showCategories: Bool
    let showEarmarks: Bool
    let calculateAverageDailySpend: Bool
    let trackRuinedDate: Bool
    let customDailySpend: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case perspectiveID = "perspective_id"
        case showFinancialTrend = "show_financial_trend"
        case showCategories = "show_categories"
        case showEarmarks = "show_earmarks"
        case calculateAverageDailySpend = "calculate_average_daily_spend"
        case trackRuinedDate = "track_ruined_date"
        case customDailySpend = "custom_daily_spend"
    }
}

struct PerspectiveSettingsInput: Encodable {
    let showFinancialTrend: Bool
    let showCategories: Bool
    let showEarmarks: Bool
    let calculateAverageDailySpend: Bool
    let trackRuinedDate: Bool
    let customDailySpend: Double?

    enum CodingKeys: String, CodingKey {
        case showFinancialTrend = "show_financial_trend"
        case showCategories = "show_categories"
        case showEarmarks = "show_earmarks"
        case calculateAverageDailySpend = "calculate_average_daily_spend"
        case trackRuinedDate = "track_ruined_date"
        case customDailySpend = "custom_daily_spend"
    }
}

struct PerspectiveDTO: Codable, Identifiable, Hashable {
    let id: String
    let userID: String
    let name: String
    let description: String
    let accessLevel: String
    let settings: PerspectiveSettingsDTO?
    let accountIDs: [String]?
    let recurringTransactionIDs: [String]?
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case name
        case description
        case accessLevel = "access_level"
        case settings
        case accountIDs = "account_ids"
        case recurringTransactionIDs = "recurring_transaction_ids"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct RecurringTransactionDTO: Codable, Identifiable, Hashable {
    let id: String
    let userID: String
    let accountID: String?
    let transferAccountID: String?
    let categoryID: String?
    let amount: Double
    let lastDateApplied: String?
    let frequency: String
    let interval: Int
    let schedule: RecurringScheduleDTO?
    let name: String
    let entity: String
    let description: String
    let reminder: Bool
    let notifyDays: Int?
    let earmark: Bool
    let cycleStartDate: String?
    let earmarkedAmount: Double
    let nextDueDate: String?
    let dueStatus: String
    let daysUntilDue: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case accountID = "account_id"
        case transferAccountID = "transfer_account_id"
        case categoryID = "category_id"
        case amount
        case lastDateApplied = "last_date_applied"
        case frequency
        case interval
        case schedule
        case name
        case entity
        case description
        case reminder
        case notifyDays = "notify_days"
        case earmark
        case cycleStartDate = "cycle_start_date"
        case earmarkedAmount = "earmarked_amount"
        case nextDueDate = "next_due_date"
        case dueStatus = "due_status"
        case daysUntilDue = "days_until_due"
    }

    var displayLabel: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName.isEmpty ? entity : trimmedName
    }
}

struct PerspectiveTrendPointDTO: Codable, Identifiable, Hashable {
    let date: String
    let totalValue: Double
    let accountValues: [String: Double]?

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date
        case totalValue = "total_value"
        case accountValues = "account_values"
    }
}

struct PerspectiveViewDTO: Codable {
    let perspective: PerspectiveDTO
    let settings: PerspectiveSettingsDTO
    let accounts: [AccountDTO]?
    let recurringTransactions: [RecurringTransactionDTO]?
    let currentTotalValue: Double
    let trend: [PerspectiveTrendPointDTO]?
    let averageDailySpend: Double?
    let ruinedDate: String?
    let daysUntilRuined: Int?

    enum CodingKeys: String, CodingKey {
        case perspective
        case settings
        case accounts
        case recurringTransactions = "recurring_transactions"
        case currentTotalValue = "current_total_value"
        case trend
        case averageDailySpend = "average_daily_spend"
        case ruinedDate = "ruined_date"
        case daysUntilRuined = "days_until_ruined"
    }
}
