import SwiftUI

// MARK: - Snapshot Account Detail (Read/Review)

struct SnapshotAccountDetailView: View {
    @EnvironmentObject private var store: SessionStore
    let account: AccountDTO

    @State private var snapshots: [AccountSnapshotDTO] = []
    @State private var flows: [AccountSnapshotFlowDTO] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var latestSnapshot: AccountSnapshotDTO? {
        snapshots.last
    }

    private var trendPoints: [DatedValuePoint] {
        snapshots.compactMap { snap in
            guard let date = LedgerCalculations.dateFromISO(snap.snapshotDate) else { return nil }
            return DatedValuePoint(isoDate: snap.snapshotDate, date: date, value: snap.value)
        }
    }

    private var flowSummary: SnapshotFlowSummary? {
        guard store.isSubscriber, let latest = latestSnapshot else { return nil }
        return LedgerCalculations.computeSnapshotFlowSummary(latestValuation: latest.value, flows: flows)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AccountKindBadge(kind: .snapshot)

                if !account.description.isEmpty {
                    Text(account.description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if let summary = flowSummary {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        MetricSummaryCard(
                            title: "Latest Valuation",
                            value: Formatters.currency(latestSnapshot?.value ?? 0),
                            subtitle: latestSnapshot.map { Formatters.displayDate(fromISO: $0.snapshotDate) }
                        )
                        MetricSummaryCard(
                            title: "Net Contributed",
                            value: Formatters.currency(summary.netContributed),
                            subtitle: "+\(Formatters.currency(summary.totalIn)) / -\(Formatters.currency(summary.totalOut))"
                        )
                        MetricSummaryCard(
                            title: "Net Gain / Loss",
                            value: Formatters.currency(summary.netGainLoss),
                            subtitle: summary.returnPercentage.map { String(format: "%+.1f%% return", $0) },
                            valueColor: summary.netGainLoss >= 0 ? .green : .red
                        )
                        MetricSummaryCard(
                            title: "Snapshots",
                            value: "\(snapshots.count)",
                            subtitle: "\(flows.count) cash flow\(flows.count == 1 ? "" : "s")"
                        )
                    }
                } else {
                    HStack(spacing: 10) {
                        MetricSummaryCard(
                            title: "Latest Valuation",
                            value: latestSnapshot.map { Formatters.currency($0.value) } ?? "—",
                            subtitle: latestSnapshot.map { Formatters.displayDate(fromISO: $0.snapshotDate) }
                        )
                        MetricSummaryCard(
                            title: "Total Snapshots",
                            value: "\(snapshots.count)"
                        )
                    }
                }

                if isLoading && snapshots.isEmpty {
                    ProgressView("Loading snapshots...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    TrendLineChartCard(
                        title: "Valuation Trend",
                        points: trendPoints,
                        tint: .indigo,
                        emptyMessage: "Add at least two snapshot dates to see a valuation trend."
                    )

                    if !snapshots.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Snapshot History")
                                .font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(snapshots.reversed().enumerated()), id: \.element.id) { index, snap in
                                    HStack {
                                        Text(Formatters.displayDate(fromISO: snap.snapshotDate))
                                            .font(.subheadline)
                                        Spacer()
                                        Text(Formatters.currency(snap.value))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(snap.value < 0 ? .red : .primary)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < snapshots.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }

                    if store.isSubscriber && !flows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Cash Flows")
                                .font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(flows.reversed().enumerated()), id: \.element.id) { index, flow in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(flow.amount >= 0 ? "Money In" : "Money Out")
                                                .font(.subheadline.weight(.medium))
                                            Text(Formatters.displayDate(fromISO: flow.flowDate))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if !flow.description.isEmpty {
                                                Text(flow.description)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(Formatters.currency(flow.amount))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(flow.amount >= 0 ? .green : .red)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < flows.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await loadData()
        }
        .task(id: account.id) {
            await loadData()
        }
    }

    private func loadData() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let fetched = try await APIClient.shared.fetchAccountSnapshots(
                token: store.standardToken,
                accountID: account.id
            )
            snapshots = fetched
            if let latest = fetched.last {
                store.accountBalances[account.id] = latest.value
            }
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }

        if store.isSubscriber {
            do {
                flows = try await APIClient.shared.fetchAccountSnapshotFlows(
                    token: store.standardToken,
                    accountID: account.id
                )
            } catch {
                // Cash flows are optional and premium-gated
            }
        }
    }
}

// MARK: - Asset Portfolio Detail (Read/Review)

struct AssetAccountDetailView: View {
    @EnvironmentObject private var store: SessionStore
    let account: AccountDTO

    @State private var summary: AssetAccountSummaryDTO?
    @State private var trend: [AssetAccountTrendPointDTO] = []
    @State private var flows: [AccountSnapshotFlowDTO] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var trendPoints: [DatedValuePoint] {
        trend.compactMap { pt in
            guard let date = LedgerCalculations.dateFromISO(pt.date) else { return nil }
            return DatedValuePoint(isoDate: pt.date, date: date, value: pt.totalValue)
        }
    }

    private var flowSummary: SnapshotFlowSummary? {
        guard store.isSubscriber, let summary else { return nil }
        return LedgerCalculations.computeSnapshotFlowSummary(latestValuation: summary.totalValue, flows: flows)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AccountKindBadge(kind: .asset)

                if !account.description.isEmpty {
                    Text(account.description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 10) {
                    MetricSummaryCard(
                        title: "Portfolio Value",
                        value: summary.map { Formatters.currency($0.totalValue) } ?? "—"
                    )
                    if let flowSummary {
                        MetricSummaryCard(
                            title: "Net Gain / Loss",
                            value: Formatters.currency(flowSummary.netGainLoss),
                            subtitle: flowSummary.returnPercentage.map { String(format: "%+.1f%% return", $0) },
                            valueColor: flowSummary.netGainLoss >= 0 ? .green : .red
                        )
                    } else {
                        let count = (summary?.stores?.count ?? 0) > 0
                            ? (summary?.stores?.count ?? 0)
                            : (summary?.assets?.count ?? 0)
                        MetricSummaryCard(
                            title: "Holdings",
                            value: "\(count)"
                        )
                    }
                }

                if isLoading && summary == nil {
                    ProgressView("Loading portfolio...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    TrendLineChartCard(
                        title: "Portfolio Trend",
                        points: trendPoints,
                        tint: .orange,
                        emptyMessage: "Add valuations across multiple dates to chart portfolio performance."
                    )

                    if let stores = summary?.stores, !stores.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Holdings")
                                .font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(stores.enumerated()), id: \.element.id) { index, item in
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.label)
                                                .font(.subheadline.weight(.semibold))
                                            Text("\(item.assetLabel) • Qty \(formattedQuantity(item.latestQuantity))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let valDate = item.latestValueDate, !valDate.isEmpty {
                                                Text("Unit \(Formatters.currency(item.latestValue)) (\(Formatters.displayDate(fromISO: valDate)))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(Formatters.currency(item.totalValue))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < stores.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    } else if let assets = summary?.assets, !assets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Holdings")
                                .font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(assets.enumerated()), id: \.element.id) { index, item in
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.label)
                                                .font(.subheadline.weight(.semibold))
                                            Text("Qty \(formattedQuantity(item.quantity)) × \(Formatters.currency(item.latestValue))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(Formatters.currency(item.totalValue))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < assets.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await loadData()
        }
        .task(id: account.id) {
            await loadData()
        }
    }

    private func formattedQuantity(_ qty: Double) -> String {
        if qty == qty.rounded() {
            return String(format: "%.0f", qty)
        }
        return String(format: "%.4f", qty)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }

    private func loadData() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let fetchedSummary = try await APIClient.shared.fetchAssetAccountSummary(
                token: store.standardToken,
                accountID: account.id
            )
            summary = fetchedSummary
            store.accountBalances[account.id] = fetchedSummary.totalValue
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }

        do {
            trend = try await APIClient.shared.fetchAssetAccountTrend(
                token: store.standardToken,
                accountID: account.id
            )
        } catch {}

        if store.isSubscriber {
            do {
                flows = try await APIClient.shared.fetchAccountSnapshotFlows(
                    token: store.standardToken,
                    accountID: account.id
                )
            } catch {}
        }
    }
}

// MARK: - Loan Account Detail (Read/Review)

struct LoanAccountDetailView: View {
    @EnvironmentObject private var store: SessionStore
    let account: AccountDTO

    @State private var records: [LoanRecordDTO] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String = ""

    private var metrics: LoanSummaryMetrics {
        LedgerCalculations.computeLoanSummary(details: account.loanDetails, records: records)
    }

    private var trendPoints: [DatedValuePoint] {
        var pts: [DatedValuePoint] = []
        if let details = account.loanDetails,
           let startDate = LedgerCalculations.dateFromISO(details.trackingStartDate ?? details.startDate) {
            let startISO = details.trackingStartDate ?? details.startDate
            let startPrincipal = details.trackingStartPrincipal ?? details.originalPrincipal
            pts.append(DatedValuePoint(isoDate: startISO, date: startDate, value: startPrincipal))
        }
        let sorted = records.sorted { $0.paymentDate < $1.paymentDate }
        for rec in sorted {
            guard let date = LedgerCalculations.dateFromISO(rec.paymentDate) else { continue }
            if let last = pts.last, last.isoDate == rec.paymentDate {
                pts[pts.count - 1] = DatedValuePoint(isoDate: rec.paymentDate, date: date, value: rec.principalRemaining)
            } else {
                pts.append(DatedValuePoint(isoDate: rec.paymentDate, date: date, value: rec.principalRemaining))
            }
        }
        return pts
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    AccountKindBadge(kind: .loan)
                    Spacer()
                    if let alertOn = account.alertOn, !alertOn.isEmpty {
                        let overdue = alertOn <= Formatters.todayISO()
                        Label(
                            "Due \(Formatters.displayDate(fromISO: alertOn))",
                            systemImage: overdue ? "bell.badge.fill" : "bell"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(overdue ? .red : .secondary)
                    }
                }

                if !account.description.isEmpty {
                    Text(account.description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    MetricSummaryCard(
                        title: "Current Principal",
                        value: Formatters.currency(metrics.currentPrincipal),
                        subtitle: "Original \(Formatters.currency(metrics.originalPrincipal))",
                        valueColor: .purple
                    )
                    MetricSummaryCard(
                        title: "Paid Down",
                        value: String(format: "%.1f%%", metrics.percentPaidDown),
                        subtitle: "\(metrics.paymentsCount) payment\(metrics.paymentsCount == 1 ? "" : "s") logged",
                        valueColor: .green
                    )
                    MetricSummaryCard(
                        title: "Observed Interest",
                        value: Formatters.currency(metrics.observedInterestPaid),
                        subtitle: metrics.isBaselineScoped ? "Since tracking baseline" : "Since origination"
                    )
                    MetricSummaryCard(
                        title: "Payments Logged",
                        value: Formatters.currency(metrics.totalPaymentsInScope),
                        subtitle: account.loanDetails?.lastPaidDate.map { "Last paid \(Formatters.displayDate(fromISO: $0))" }
                    )
                }

                if isLoading && records.isEmpty {
                    ProgressView("Loading loan ledger...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    TrendLineChartCard(
                        title: "Principal Remaining",
                        points: trendPoints,
                        tint: .purple,
                        emptyMessage: "Log at least one loan payment to view principal paydown."
                    )

                    if !records.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Payment History")
                                .font(.headline)
                            VStack(spacing: 0) {
                                ForEach(Array(records.reversed().enumerated()), id: \.element.id) { index, rec in
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(Formatters.displayDate(fromISO: rec.paymentDate))
                                                .font(.subheadline.weight(.semibold))
                                            if !rec.description.isEmpty {
                                                Text(rec.description)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text("Paid \(Formatters.currency(rec.paymentAmount))")
                                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(.green)
                                            Text("Left \(Formatters.currency(rec.principalRemaining))")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)

                                    if index < records.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }

                    Text("Observed interest is estimated from user-entered payments and principal balances for informational tracking only.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await loadData()
        }
        .task(id: account.id) {
            await loadData()
        }
    }

    private func loadData() async {
        guard store.isSignedIn else { return }
        store.recordActivityAndMaybeRefresh()
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let fetched = try await APIClient.shared.fetchLoanRecords(
                token: store.standardToken,
                accountID: account.id
            )
            records = fetched
            let summary = LedgerCalculations.computeLoanSummary(details: account.loanDetails, records: fetched)
            store.accountBalances[account.id] = summary.currentPrincipal
        } catch let err as APIError {
            store.handleGlobalAPIError(err)
            errorMessage = err.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
