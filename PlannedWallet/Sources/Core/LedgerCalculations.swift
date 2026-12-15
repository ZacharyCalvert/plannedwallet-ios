import Foundation

enum ChartTimeWindow: String, CaseIterable, Identifiable {
    case days30 = "30D"
    case days90 = "90D"
    case year1 = "1Y"
    case all = "All"

    var id: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .days30: return 30
        case .days90: return 90
        case .year1: return 365
        case .all: return nil
        }
    }
}

struct CheckingRecordRow: Identifiable, Hashable {
    let record: CheckingRecordDTO
    let runningBalance: Double

    var id: String { record.id }
}

struct CheckingBalanceTotals: Equatable {
    let sentBalance: Double
    let clearedBalance: Double
    let pendingCount: Int
    let clearedCount: Int
}

struct DatedValuePoint: Identifiable, Equatable {
    let isoDate: String
    let date: Date
    let value: Double

    var id: String { isoDate }
}

struct SnapshotFlowSummary: Equatable {
    let totalIn: Double
    let totalOut: Double
    let netContributed: Double
    let netGainLoss: Double
    let returnPercentage: Double?
}

struct LoanSummaryMetrics: Equatable {
    let currentPrincipal: Double
    let originalPrincipal: Double
    let percentPaidDown: Double
    let paymentsCount: Int
    let totalPaymentsInScope: Double
    let observedInterestPaid: Double
    let isBaselineScoped: Bool
}

struct CategoryBreakdownRow: Identifiable, Equatable {
    let id: String
    let name: String
    let totalAmount: Double
    let recordCount: Int
    let sharePercentage: Double
}

enum LedgerCalculations {
    /// Parses a "YYYY-MM-DD" (or ISO timestamp prefix) into a local midnight Date without timezone drift.
    static func dateFromISO(_ iso: String, calendar: Calendar = .current) -> Date? {
        let prefix = String(iso.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: year, month: month, day: day))
    }

    static func sortAccountsForDisplay(_ accounts: [AccountDTO]) -> [AccountDTO] {
        accounts.sorted { lhs, rhs in
            if lhs.kind.sortOrder != rhs.kind.sortOrder {
                return lhs.kind.sortOrder < rhs.kind.sortOrder
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Computes bottom-up running balances for transactional records returned in newest-first order
    /// (`date_sent DESC, created_at DESC`). The oldest record at the bottom matches its own value;
    /// the newest record at the top equals the cumulative total of all transactions.
    static func computeCheckingRows(_ records: [CheckingRecordDTO]) -> [CheckingRecordRow] {
        guard !records.isEmpty else { return [] }
        var rows = [CheckingRecordRow]()
        rows.reserveCapacity(records.count)
        var running = 0.0
        for record in records.reversed() {
            running = ((running + record.value) * 100).rounded() / 100
            rows.append(CheckingRecordRow(record: record, runningBalance: running))
        }
        return rows.reversed()
    }

    static func computeCheckingTotals(_ records: [CheckingRecordDTO]) -> CheckingBalanceTotals {
        var sent = 0.0
        var cleared = 0.0
        var pendingCount = 0
        var clearedCount = 0
        for record in records {
            sent += record.value
            if record.isCleared {
                cleared += record.value
                clearedCount += 1
            } else {
                pendingCount += 1
            }
        }
        return CheckingBalanceTotals(
            sentBalance: (sent * 100).rounded() / 100,
            clearedBalance: (cleared * 100).rounded() / 100,
            pendingCount: pendingCount,
            clearedCount: clearedCount
        )
    }

    /// Aggregates transactional records chronologically by `date_sent` into end-of-day running balance points.
    static func computeCheckingTrend(
        _ records: [CheckingRecordDTO],
        calendar: Calendar = .current
    ) -> [DatedValuePoint] {
        guard !records.isEmpty else { return [] }
        var dailyDelta: [String: Double] = [:]
        for record in records {
            let day = String(record.dateSent.prefix(10))
            dailyDelta[day, default: 0] += record.value
        }
        let sortedDays = dailyDelta.keys.sorted()
        var running = 0.0
        var points: [DatedValuePoint] = []
        points.reserveCapacity(sortedDays.count)
        for day in sortedDays {
            running = ((running + (dailyDelta[day] ?? 0)) * 100).rounded() / 100
            if let date = dateFromISO(day, calendar: calendar) {
                points.append(DatedValuePoint(isoDate: day, date: date, value: running))
            }
        }
        return points
    }

    static func filterPoints(
        _ points: [DatedValuePoint],
        window: ChartTimeWindow,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [DatedValuePoint] {
        guard let days = window.dayCount, !points.isEmpty else { return points }
        let anchor = max(referenceDate, points.last?.date ?? referenceDate)
        guard let cutoff = calendar.date(byAdding: .day, value: -days, to: anchor) else {
            return points
        }
        let filtered = points.filter { $0.date >= cutoff }
        return filtered.isEmpty ? points : filtered
    }

    /// Aggregates negative expense records (`value < 0`) by category, sorted largest-spend first.
    static func computeExpenseBreakdown(
        records: [CheckingRecordDTO],
        categories: [CategoryDTO]
    ) -> [CategoryBreakdownRow] {
        let nameByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        var totals: [String: (name: String, amount: Double, count: Int)] = [:]
        var grandTotal = 0.0

        for record in records where record.value < 0 {
            let absVal = abs(record.value)
            grandTotal += absVal
            let key = record.categoryID ?? "__uncategorized__"
            let label = record.categoryID.flatMap { nameByID[$0] } ?? "Uncategorized"
            let current = totals[key] ?? (name: label, amount: 0, count: 0)
            totals[key] = (name: label, amount: current.amount + absVal, count: current.count + 1)
        }

        guard grandTotal > 0 else { return [] }
        return totals.map { key, entry in
            let rounded = (entry.amount * 100).rounded() / 100
            let pct = (entry.amount / grandTotal) * 100.0
            return CategoryBreakdownRow(
                id: key,
                name: entry.name,
                totalAmount: rounded,
                recordCount: entry.count,
                sharePercentage: pct
            )
        }
        .sorted { lhs, rhs in
            if lhs.totalAmount != rhs.totalAmount { return lhs.totalAmount > rhs.totalAmount }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func computeSnapshotFlowSummary(
        latestValuation: Double,
        flows: [AccountSnapshotFlowDTO]
    ) -> SnapshotFlowSummary? {
        guard !flows.isEmpty else { return nil }
        var totalIn = 0.0
        var totalOut = 0.0
        for flow in flows {
            if flow.amount > 0 {
                totalIn += flow.amount
            } else if flow.amount < 0 {
                totalOut += abs(flow.amount)
            }
        }
        let netContributed = totalIn - totalOut
        let netGainLoss = (latestValuation + totalOut) - totalIn
        let returnPct: Double? = totalIn > 0 ? (netGainLoss / totalIn) * 100.0 : nil
        return SnapshotFlowSummary(
            totalIn: (totalIn * 100).rounded() / 100,
            totalOut: (totalOut * 100).rounded() / 100,
            netContributed: (netContributed * 100).rounded() / 100,
            netGainLoss: (netGainLoss * 100).rounded() / 100,
            returnPercentage: returnPct
        )
    }

    static func computeLoanSummary(
        details: LoanDetailsDTO?,
        records: [LoanRecordDTO]
    ) -> LoanSummaryMetrics {
        let sorted = records.sorted { lhs, rhs in
            if lhs.paymentDate != rhs.paymentDate {
                return lhs.paymentDate < rhs.paymentDate
            }
            return lhs.createdAt < rhs.createdAt
        }
        let original = details?.originalPrincipal ?? sorted.first?.principalRemaining ?? 0
        let currentPrincipal = sorted.last?.principalRemaining ?? details?.trackingStartPrincipal ?? original
        let percentPaid: Double
        if original > 0 {
            percentPaid = max(0, min(100, ((original - currentPrincipal) / original) * 100.0))
        } else {
            percentPaid = 0
        }

        let isScoped = (details?.trackingStartDate != nil && details?.trackingStartPrincipal != nil)
        let baselineDate = details?.trackingStartDate
        let baselinePrincipal = details?.trackingStartPrincipal ?? original
        let scopedRecords: [LoanRecordDTO]
        if let baselineDate {
            scopedRecords = sorted.filter { $0.paymentDate >= baselineDate }
        } else {
            scopedRecords = sorted
        }
        let totalPayments = scopedRecords.reduce(0.0) { $0 + $1.paymentAmount }
        let principalReduced = max(0, baselinePrincipal - currentPrincipal)
        let observedInterest = max(0, totalPayments - principalReduced)

        return LoanSummaryMetrics(
            currentPrincipal: (currentPrincipal * 100).rounded() / 100,
            originalPrincipal: (original * 100).rounded() / 100,
            percentPaidDown: percentPaid,
            paymentsCount: records.count,
            totalPaymentsInScope: (totalPayments * 100).rounded() / 100,
            observedInterestPaid: (observedInterest * 100).rounded() / 100,
            isBaselineScoped: isScoped
        )
    }
}
