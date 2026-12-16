import Foundation

enum WidgetSlotChoice: Equatable {
    case autoFill
    case none
    case account(String)
}

/// Thread-safe currency, date, and account-sorting helpers.
/// Uses value-type FormatStyles and per-call Calendar extraction (no shared mutable Foundation formatters).
enum Formatters {
    private static let enUSLocale = Locale(identifier: "en_US")

    static func currency(_ amount: Double) -> String {
        let clean = amount == 0 ? 0 : amount
        let absFormatted = abs(clean).formatted(
            .currency(code: "USD")
                .locale(enUSLocale)
                .precision(.fractionLength(2))
        )
        return clean < 0 ? "-\(absFormatted)" : absFormatted
    }

    static func todayISO(now: Date = Date(), calendar: Calendar = .current) -> String {
        isoString(from: now, calendar: calendar)
    }

    static func isoString(from date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let comps = gregorian.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Formats an ISO-8601 date or timestamp prefix ("YYYY-MM-DD...") as "MM/DD/YYYY" without timezone shifting.
    static func displayDate(fromISO iso: String) -> String {
        let prefix = String(iso.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else {
            return iso
        }
        return String(format: "%02d/%02d/%04d", month, day, year)
    }

    static func parsePositiveAmount(_ raw: String) -> Double? {
        let cleaned = raw
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value.isFinite, value > 0 else {
            return nil
        }
        return (value * 100).rounded() / 100
    }

    /// Prioritizes Credit Card accounts first for fast card-purchase entry, followed by Checking and Savings.
    static func sortAccountsPrioritizingCreditCards(_ accounts: [MobileAccountSummary]) -> [MobileAccountSummary] {
        accounts.sorted { lhs, rhs in
            let lRank = accountSortRank(lhs.type)
            let rRank = accountSortRank(rhs.type)
            if lRank != rRank { return lRank < rRank }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Places the widget's configured default account in slot 0 (leftmost), followed by the remaining sorted accounts.
    static func orderAccountsWithPreferredFirst(
        _ accounts: [MobileAccountSummary],
        preferredID: String?
    ) -> [MobileAccountSummary] {
        orderAccountsForSlots(accounts, preferredIDs: [preferredID], limit: accounts.count)
    }

    /// Resolves up to `limit` widget slots, pinning any chosen account ID to its exact slot index
    /// and auto-filling unset or duplicate slots with the highest-priority remaining accounts.
    static func orderAccountsForSlots(
        _ accounts: [MobileAccountSummary],
        preferredIDs: [String?],
        limit: Int
    ) -> [MobileAccountSummary] {
        let count = max(0, limit)
        let choices: [WidgetSlotChoice] = (0..<count).map { idx in
            if idx < preferredIDs.count, let id = preferredIDs[idx], !id.isEmpty {
                return .account(id)
            }
            return .autoFill
        }
        return resolveAccountSlots(accounts, choices: choices)
    }

    /// Resolves explicit per-slot widget choices:
    /// - `.account(id)`: pins that account in the slot (deduplicated).
    /// - `.autoFill`: fills the slot with the highest-priority remaining account.
    /// - `.none`: explicitly leaves the slot empty (omitted from the rendered cards).
    static func resolveAccountSlots(
        _ accounts: [MobileAccountSummary],
        choices: [WidgetSlotChoice]
    ) -> [MobileAccountSummary] {
        let sorted = sortAccountsPrioritizingCreditCards(accounts)
        guard !choices.isEmpty, !sorted.isEmpty else { return [] }

        var slots = [MobileAccountSummary?](repeating: nil, count: choices.count)
        var usedIDs = Set<String>()

        for (index, choice) in choices.enumerated() {
            guard case .account(let id) = choice, !id.isEmpty, !usedIDs.contains(id),
                  let match = sorted.first(where: { $0.id == id }) else {
                continue
            }
            slots[index] = match
            usedIDs.insert(match.id)
        }

        var remaining = sorted.filter { !usedIDs.contains($0.id) }
        for (index, choice) in choices.enumerated() where slots[index] == nil {
            if case .none = choice {
                continue
            }
            if !remaining.isEmpty {
                slots[index] = remaining.removeFirst()
            }
        }
        return slots.compactMap { $0 }
    }

    /// Case-insensitive vendor autocomplete triggered once at least 2 characters are entered.
    /// Prefix matches rank ahead of mid-string matches, preserving the server's recency order within each group.
    static func matchVendors(
        _ vendors: [MobileVendorSummary],
        query: String,
        limit: Int = 6
    ) -> [MobileVendorSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, limit > 0 else { return [] }

        var prefixMatches: [MobileVendorSummary] = []
        var containsMatches: [MobileVendorSummary] = []

        for vendor in vendors {
            let candidate = vendor.entity.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty,
                  candidate.caseInsensitiveCompare(trimmed) != .orderedSame,
                  candidate.localizedCaseInsensitiveContains(trimmed) else {
                continue
            }
            if candidate.range(of: trimmed, options: [.caseInsensitive, .anchored]) != nil {
                prefixMatches.append(vendor)
            } else {
                containsMatches.append(vendor)
            }
        }
        return Array((prefixMatches + containsMatches).prefix(limit))
    }

    private static func accountSortRank(_ type: String) -> Int {
        switch type.lowercased() {
        case "credit card", "credit_card": return 0
        case "checking": return 1
        case "savings": return 2
        default: return 3
        }
    }
}
