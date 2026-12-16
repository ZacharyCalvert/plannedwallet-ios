import Foundation

enum BudgetWindow: String, CaseIterable, Identifiable {
    case all = "all"
    case days7 = "7d"
    case days30 = "30d"
    case days90 = "90d"
    case year1 = "1y"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Start"
        case .days7: return "7d"
        case .days30: return "30d"
        case .days90: return "90d"
        case .year1: return "1Y"
        }
    }

    var dayCount: Int {
        switch self {
        case .all: return 0
        case .days7: return 7
        case .days30: return 30
        case .days90: return 90
        case .year1: return 365
        }
    }

    static var spendWindows: [BudgetWindow] { [.days7, .days30, .days90, .year1] }
    static var ledgerWindows: [BudgetWindow] { [.all, .days7, .days30, .days90, .year1] }
}

struct BudgetDailyPoint: Identifiable, Equatable {
    let isoDate: String
    let date: Date
    let spend: Double
    let dailyLimit: Double
    let dailyDelta: Double
    let cumulativeSaved: Double
    let onBudget: Bool

    var id: String { isoDate }
}

struct BudgetLedgerRow: Identifiable, Equatable {
    let id: String
    let accountID: String
    let accountName: String
    let dateSent: String
    let entity: String
    let description: String
    let categoryID: String?
    let categoryName: String
    let amountSpent: Double
    let createdAt: String
}

struct BudgetSpendSummary: Equatable {
    let window: BudgetWindow
    let startDate: String
    let endDate: String
    let daysTracked: Int
    let daysOnBudget: Int
    let daysOffBudget: Int
    let totalSpend: Double
    let totalAllowance: Double
    let netSavings: Double
    let dailyPoints: [BudgetDailyPoint]
    let ledgerEntries: [BudgetLedgerRow]
}

struct RecommendedDailySpend: Equatable {
    let dailyIncome: Double
    let dailyBills: Double
    let recommendedLimit: Double
}

struct IncomeSummaryMetrics: Equatable {
    let estimatedMonthly: Double
    let estimatedAnnual: Double
    let activeCount: Int
    let dueOrOverdueCount: Int
}

enum BudgetCalculations {
    private static func roundCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal
    }

    static func addDaysISO(_ isoDate: String, deltaDays: Int) -> String {
        guard let base = LedgerCalculations.dateFromISO(isoDate, calendar: utcCalendar),
              let shifted = utcCalendar.date(byAdding: .day, value: deltaDays, to: base) else {
            return isoDate
        }
        return Formatters.isoString(from: shifted, calendar: utcCalendar)
    }

    static func diffDaysInclusive(startISO: String, endISO: String) -> Int {
        guard let start = LedgerCalculations.dateFromISO(startISO, calendar: utcCalendar),
              let end = LedgerCalculations.dateFromISO(endISO, calendar: utcCalendar) else {
            return 0
        }
        let days = utcCalendar.dateComponents([.day], from: start, to: end).day ?? 0
        return max(0, days + 1)
    }

    static func dailyMultiplier(for frequency: String) -> Double {
        RecurringFrequencyOption(rawValue: frequency.lowercased())?.dailyMultiplier ?? (12.0 / 365.0)
    }

    static func computeRecommendedDailySpend(
        recurringTransactions: [RecurringTransactionDTO]
    ) -> RecommendedDailySpend {
        var dailyIncome = 0.0
        var dailyBills = 0.0
        for tx in recurringTransactions {
            let interval = Double(max(1, tx.interval))
            let rate = dailyMultiplier(for: tx.frequency) / interval
            if tx.amount > 0 {
                dailyIncome += tx.amount * rate
            } else if tx.amount < 0 {
                dailyBills += abs(tx.amount) * rate
            }
        }
        let roundedIncome = roundCents(dailyIncome)
        let roundedBills = roundCents(dailyBills)
        return RecommendedDailySpend(
            dailyIncome: roundedIncome,
            dailyBills: roundedBills,
            recommendedLimit: roundCents(roundedIncome - roundedBills)
        )
    }

    static func computeIncomeSummary(incomes: [RecurringTransactionDTO]) -> IncomeSummaryMetrics {
        var dailyTotal = 0.0
        var dueCount = 0
        for item in incomes where item.amount > 0 {
            let rate = dailyMultiplier(for: item.frequency) / Double(max(1, item.interval))
            dailyTotal += item.amount * rate
            if item.dueStatus == "overdue" || item.dueStatus == "upcoming" {
                dueCount += 1
            }
        }
        let annual = roundCents(dailyTotal * 365.0)
        let monthly = roundCents(annual / 12.0)
        return IncomeSummaryMetrics(
            estimatedMonthly: monthly,
            estimatedAnnual: annual,
            activeCount: incomes.count,
            dueOrOverdueCount: dueCount
        )
    }

    static func sortRecurringForDisplay(_ items: [RecurringTransactionDTO]) -> [RecurringTransactionDTO] {
        items.sorted { lhs, rhs in
            let lRank = dueStatusRank(lhs.dueStatus)
            let rRank = dueStatusRank(rhs.dueStatus)
            if lRank != rRank { return lRank < rRank }
            let lDue = lhs.nextDueDate ?? "9999-12-31"
            let rDue = rhs.nextDueDate ?? "9999-12-31"
            if lDue != rDue { return lDue < rDue }
            return lhs.displayLabel.localizedCaseInsensitiveCompare(rhs.displayLabel) == .orderedAscending
        }
    }

    private static func dueStatusRank(_ status: String) -> Int {
        switch status.lowercased() {
        case "overdue": return 0
        case "upcoming": return 1
        case "scheduled": return 2
        default: return 3
        }
    }

    static func formatIntervalLabel(frequency: String, interval: Int) -> String {
        let count = max(1, interval)
        switch frequency.lowercased() {
        case "weekly":
            return count == 1 ? "Weekly" : "Every \(count) weeks"
        case "bi-monthly":
            return count == 1 ? "Bi-Monthly" : "Every \(count) bi-months"
        case "monthly":
            return count == 1 ? "Monthly" : "Every \(count) months"
        case "yearly":
            return count == 1 ? "Yearly" : "Every \(count) years"
        default:
            return frequency.capitalized
        }
    }

    static func findMatchingLedgerBudgets(
        budgets: [BudgetDTO],
        accountID: String,
        recordValue: Double,
        dateSent: String,
        categoryID: String?
    ) -> [BudgetDTO] {
        guard recordValue < 0 else { return [] }
        return budgets.filter { budget in
            guard budget.kind == .ledger else { return false }
            guard budget.accountIDs.contains(accountID) else { return false }
            if let start = budget.startDate, !start.isEmpty, dateSent < start { return false }
            if let categoryID, !categoryID.isEmpty, budget.excludedCategoryIDs.contains(categoryID) {
                return false
            }
            return true
        }
    }

    /// Computes Budget by Spend daily points and spend ledger matching frontend-ui/lib/budgets.ts.
    static func computeBudgetSpendSummary(
        budget: BudgetDTO,
        window: BudgetWindow,
        recordsByAccountID: [String: [CheckingRecordDTO]],
        accounts: [AccountDTO],
        categories: [CategoryDTO],
        asOfDate: String? = nil
    ) -> BudgetSpendSummary {
        let endDate = asOfDate ?? Formatters.todayISO()
        let daysTracked = window.dayCount > 0 ? window.dayCount : 30
        let startDate = addDaysISO(endDate, deltaDays: -(daysTracked - 1))

        let accountNames = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let excludedSet = Set(budget.excludedCategoryIDs)

        var spendByDay: [String: Double] = [:]
        var ledgerRows: [BudgetLedgerRow] = []

        for accountID in budget.accountIDs {
            let records = recordsByAccountID[accountID] ?? []
            let accountName = accountNames[accountID] ?? "Account"
            for rec in records {
                let day = String(rec.dateSent.prefix(10))
                guard rec.value < 0, day >= startDate, day <= endDate else { continue }
                if let catID = rec.categoryID, excludedSet.contains(catID) { continue }
                let spent = abs(rec.value)
                spendByDay[day, default: 0] += spent
                ledgerRows.append(BudgetLedgerRow(
                    id: rec.id,
                    accountID: accountID,
                    accountName: accountName,
                    dateSent: day,
                    entity: rec.entity,
                    description: rec.description,
                    categoryID: rec.categoryID,
                    categoryName: rec.categoryID.flatMap { categoryNames[$0] } ?? "Uncategorized",
                    amountSpent: roundCents(spent),
                    createdAt: rec.createdAt
                ))
            }
        }

        ledgerRows.sort { lhs, rhs in
            if lhs.dateSent != rhs.dateSent { return lhs.dateSent > rhs.dateSent }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id < rhs.id
        }

        return buildSummary(
            window: window,
            startDate: startDate,
            endDate: endDate,
            daysTracked: daysTracked,
            dailyLimit: budget.dailySpendLimit,
            spendLookup: { spendByDay[$0] ?? 0 },
            ledgerRows: ledgerRows
        )
    }

    /// Computes Budget by Ledger daily points and ledger rows matching frontend-ui/lib/budgets.ts.
    static func computeBudgetLedgerSummary(
        budget: BudgetDTO,
        window: BudgetWindow,
        entries: [BudgetLedgerEntryDTO],
        accounts: [AccountDTO],
        categories: [CategoryDTO],
        asOfDate: String? = nil
    ) -> BudgetSpendSummary {
        let endDate = asOfDate ?? Formatters.todayISO()
        let effectiveStart: String
        if window == .all {
            if let start = budget.startDate, !start.isEmpty {
                effectiveStart = start
            } else if let earliest = entries.map({ String($0.entryDate.prefix(10)) }).min() {
                effectiveStart = earliest
            } else {
                effectiveStart = endDate
            }
        } else {
            let windowStart = addDaysISO(endDate, deltaDays: -(max(1, window.dayCount) - 1))
            if let start = budget.startDate, !start.isEmpty, start > windowStart {
                effectiveStart = start
            } else {
                effectiveStart = windowStart
            }
        }

        let daysTracked = effectiveStart <= endDate
            ? diffDaysInclusive(startISO: effectiveStart, endISO: endDate)
            : 0

        let accountNames = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })

        var netByDay: [String: Double] = [:]
        var ledgerRows: [BudgetLedgerRow] = []

        for entry in entries {
            let day = String(entry.entryDate.prefix(10))
            guard day >= effectiveStart, day <= endDate else { continue }
            netByDay[day, default: 0] += entry.amount
            let sourceName: String
            if let srcID = entry.sourceAccountID, !srcID.isEmpty {
                sourceName = accountNames[srcID] ?? "Linked Account"
            } else {
                sourceName = "Standalone"
            }
            ledgerRows.append(BudgetLedgerRow(
                id: entry.id,
                accountID: entry.sourceAccountID ?? "",
                accountName: sourceName,
                dateSent: day,
                entity: entry.entity,
                description: entry.description,
                categoryID: entry.categoryID,
                categoryName: entry.categoryID.flatMap { categoryNames[$0] } ?? "Uncategorized",
                amountSpent: roundCents(-entry.amount),
                createdAt: entry.createdAt
            ))
        }

        ledgerRows.sort { lhs, rhs in
            if lhs.dateSent != rhs.dateSent { return lhs.dateSent > rhs.dateSent }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id < rhs.id
        }

        return buildSummary(
            window: window,
            startDate: effectiveStart,
            endDate: endDate,
            daysTracked: daysTracked,
            dailyLimit: budget.dailySpendLimit,
            spendLookup: { roundCents(-(netByDay[$0] ?? 0)) },
            ledgerRows: ledgerRows
        )
    }

    static func expenseBreakdown(from summary: BudgetSpendSummary) -> [CategoryBreakdownRow] {
        var totals: [String: (name: String, amount: Double, count: Int)] = [:]
        var grandTotal = 0.0
        for row in summary.ledgerEntries where row.amountSpent > 0 {
            grandTotal += row.amountSpent
            let key = row.categoryID ?? "__uncategorized__"
            let curr = totals[key] ?? (name: row.categoryName, amount: 0, count: 0)
            totals[key] = (name: curr.name, amount: curr.amount + row.amountSpent, count: curr.count + 1)
        }
        guard grandTotal > 0 else { return [] }
        return totals.map { key, entry in
            CategoryBreakdownRow(
                id: key,
                name: entry.name,
                totalAmount: roundCents(entry.amount),
                recordCount: entry.count,
                sharePercentage: (entry.amount / grandTotal) * 100.0
            )
        }
        .sorted { lhs, rhs in
            if lhs.totalAmount != rhs.totalAmount { return lhs.totalAmount > rhs.totalAmount }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static func buildSummary(
        window: BudgetWindow,
        startDate: String,
        endDate: String,
        daysTracked: Int,
        dailyLimit: Double,
        spendLookup: (String) -> Double,
        ledgerRows: [BudgetLedgerRow]
    ) -> BudgetSpendSummary {
        var dailyPoints: [BudgetDailyPoint] = []
        dailyPoints.reserveCapacity(daysTracked)
        var daysOn = 0
        var daysOff = 0
        var totalSpend = 0.0
        var cumulativeSaved = 0.0

        for idx in 0..<daysTracked {
            let iso = addDaysISO(startDate, deltaDays: idx)
            let spend = roundCents(spendLookup(iso))
            let dailyDelta = roundCents(dailyLimit - spend)
            cumulativeSaved = roundCents(cumulativeSaved + dailyDelta)
            let onBudget = dailyDelta >= 0
            if onBudget { daysOn += 1 } else { daysOff += 1 }
            totalSpend = roundCents(totalSpend + spend)
            if let date = LedgerCalculations.dateFromISO(iso) {
                dailyPoints.append(BudgetDailyPoint(
                    isoDate: iso,
                    date: date,
                    spend: spend,
                    dailyLimit: dailyLimit,
                    dailyDelta: dailyDelta,
                    cumulativeSaved: cumulativeSaved,
                    onBudget: onBudget
                ))
            }
        }

        let totalAllowance = roundCents(Double(daysTracked) * dailyLimit)
        return BudgetSpendSummary(
            window: window,
            startDate: startDate,
            endDate: endDate,
            daysTracked: daysTracked,
            daysOnBudget: daysOn,
            daysOffBudget: daysOff,
            totalSpend: totalSpend,
            totalAllowance: totalAllowance,
            netSavings: roundCents(totalAllowance - totalSpend),
            dailyPoints: dailyPoints,
            ledgerEntries: ledgerRows
        )
    }
}
