import Foundation

enum BudgetKind: String, Hashable {
    case spend
    case ledger

    init(raw: String) {
        self = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "ledger" ? .ledger : .spend
    }

    var displayName: String {
        switch self {
        case .spend: return "Budget by Spend"
        case .ledger: return "Budget by Ledger"
        }
    }

    var shortLabel: String {
        switch self {
        case .spend: return "Spend"
        case .ledger: return "Ledger"
        }
    }
}

struct BudgetDTO: Codable, Identifiable, Hashable {
    let id: String
    let userID: String
    let name: String
    let description: String
    let budgetType: String
    let dailySpendLimit: Double
    let startDate: String?
    let accountIDs: [String]
    let excludedCategoryIDs: [String]
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case name
        case description
        case budgetType = "budget_type"
        case dailySpendLimit = "daily_spend_limit"
        case startDate = "start_date"
        case accountIDs = "account_ids"
        case excludedCategoryIDs = "excluded_category_ids"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var kind: BudgetKind {
        BudgetKind(raw: budgetType)
    }
}

struct BudgetLedgerEntryDTO: Codable, Identifiable, Hashable {
    let id: String
    let budgetID: String
    let sourceAccountID: String?
    let categoryID: String?
    let amount: Double
    let entryDate: String
    let entity: String
    let description: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case budgetID = "budget_id"
        case sourceAccountID = "source_account_id"
        case categoryID = "category_id"
        case amount
        case entryDate = "entry_date"
        case entity
        case description
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

/// Strict JSON payload for POST/PUT /api/v1/budgets/{budgetId}/entries.
struct BudgetLedgerEntryWriteRequest: Encodable {
    let sourceAccountID: String?
    let categoryID: String?
    let amount: Double
    let entryDate: String
    let entity: String
    let description: String

    enum CodingKeys: String, CodingKey {
        case sourceAccountID = "source_account_id"
        case categoryID = "category_id"
        case amount
        case entryDate = "entry_date"
        case entity
        case description
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let sourceAccountID, !sourceAccountID.isEmpty {
            try container.encode(sourceAccountID, forKey: .sourceAccountID)
        } else {
            try container.encodeNil(forKey: .sourceAccountID)
        }
        if let categoryID, !categoryID.isEmpty {
            try container.encode(categoryID, forKey: .categoryID)
        } else {
            try container.encodeNil(forKey: .categoryID)
        }
        try container.encode(amount, forKey: .amount)
        try container.encode(entryDate, forKey: .entryDate)
        try container.encode(entity, forKey: .entity)
        try container.encode(description, forKey: .description)
    }
}

// MARK: - Recurring Transactions (Income & Bills)

enum RecurringFrequencyOption: String, CaseIterable, Identifiable {
    case weekly
    case biMonthly = "bi-monthly"
    case monthly
    case yearly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weekly: return "Weekly"
        case .biMonthly: return "Bi-Monthly"
        case .monthly: return "Monthly"
        case .yearly: return "Yearly"
        }
    }

    var defaultNotifyDays: Int {
        switch self {
        case .weekly: return 2
        case .biMonthly: return 3
        case .monthly: return 7
        case .yearly: return 30
        }
    }

    var dailyMultiplier: Double {
        switch self {
        case .weekly: return 1.0 / 7.0
        case .biMonthly: return 24.0 / 365.0
        case .monthly: return 12.0 / 365.0
        case .yearly: return 1.0 / 365.0
        }
    }
}

struct RecurringScheduleDTO: Codable, Hashable {
    let type: String
    let scope: String
    let nth: Int?
    let weekday: String?
    let day: Int?
    let month: Int?
}

struct RecurringTransactionWriteRequest: Encodable {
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

    enum CodingKeys: String, CodingKey {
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
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let accountID, !accountID.isEmpty {
            try container.encode(accountID, forKey: .accountID)
        } else {
            try container.encodeNil(forKey: .accountID)
        }
        if let transferAccountID, !transferAccountID.isEmpty {
            try container.encode(transferAccountID, forKey: .transferAccountID)
        } else {
            try container.encodeNil(forKey: .transferAccountID)
        }
        if let categoryID, !categoryID.isEmpty {
            try container.encode(categoryID, forKey: .categoryID)
        } else {
            try container.encodeNil(forKey: .categoryID)
        }
        try container.encode(amount, forKey: .amount)
        if let lastDateApplied, !lastDateApplied.isEmpty {
            try container.encode(lastDateApplied, forKey: .lastDateApplied)
        } else {
            try container.encodeNil(forKey: .lastDateApplied)
        }
        try container.encode(frequency, forKey: .frequency)
        try container.encode(interval, forKey: .interval)
        if let schedule {
            try container.encode(schedule, forKey: .schedule)
        } else {
            try container.encodeNil(forKey: .schedule)
        }
        try container.encode(name, forKey: .name)
        try container.encode(entity, forKey: .entity)
        try container.encode(description, forKey: .description)
        try container.encode(reminder, forKey: .reminder)
        if reminder, let notifyDays {
            try container.encode(notifyDays, forKey: .notifyDays)
        } else {
            try container.encodeNil(forKey: .notifyDays)
        }
        try container.encode(earmark, forKey: .earmark)
    }
}

struct RecurringTransactionApplyRequest: Encodable {
    let accountID: String?
    let date: String?
    let dateCleared: String?

    enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case date
        case dateCleared = "date_cleared"
    }
}

struct RecurringTransactionApplyResponse: Codable {
    let recurringTransaction: RecurringTransactionDTO
    let record: CheckingRecordDTO
    let transferRecord: CheckingRecordDTO?
    let transferSnapshotFlow: AccountSnapshotFlowDTO?

    enum CodingKeys: String, CodingKey {
        case recurringTransaction = "recurring_transaction"
        case record
        case transferRecord = "transfer_record"
        case transferSnapshotFlow = "transfer_snapshot_flow"
    }
}
