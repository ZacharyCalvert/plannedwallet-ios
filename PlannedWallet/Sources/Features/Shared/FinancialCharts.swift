import Charts
import SwiftUI

extension AccountKind {
    var tintColor: Color {
        switch self {
        case .checking: return .green
        case .savings: return .blue
        case .creditCard: return .pink
        case .snapshot: return .indigo
        case .asset: return .orange
        case .loan: return .purple
        case .unknown: return .secondary
        }
    }
}

struct AccountKindBadge: View {
    let kind: AccountKind

    var body: some View {
        Label(kind.displayName, systemImage: kind.systemImage)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(kind.tintColor.opacity(0.14))
            .foregroundStyle(kind.tintColor)
            .clipShape(Capsule())
    }
}

struct MetricSummaryCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var valueColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(valueColor)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct TrendLineChartCard: View {
    let title: String
    let points: [DatedValuePoint]
    var tint: Color = .accentColor
    var emptyMessage: String = "Not enough data points yet to plot a trend."

    @State private var selectedWindow: ChartTimeWindow = .days90
    @State private var selectedDate: Date?

    private var visiblePoints: [DatedValuePoint] {
        LedgerCalculations.filterPoints(points, window: selectedWindow)
    }

    private var activePoint: DatedValuePoint? {
        guard let selectedDate, !visiblePoints.isEmpty else { return nil }
        return visiblePoints.min(by: {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        })
    }

    private var windowDelta: Double? {
        guard let first = visiblePoints.first, let last = visiblePoints.last, visiblePoints.count >= 2 else {
            return nil
        }
        return ((last.value - first.value) * 100).rounded() / 100
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    if let active = activePoint {
                        Text("\(Formatters.displayDate(fromISO: active.isoDate)): \(Formatters.currency(active.value))")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(tint)
                    } else if let delta = windowDelta {
                        let prefix = delta >= 0 ? "+" : ""
                        Text("\(prefix)\(Formatters.currency(delta)) in \(selectedWindow.rawValue)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(delta >= 0 ? .green : .red)
                    }
                }
                Spacer()
                Picker("Window", selection: $selectedWindow) {
                    ForEach(ChartTimeWindow.allCases) { window in
                        Text(window.rawValue).tag(window)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 190)
            }

            if visiblePoints.count < 2 {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(emptyMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                Chart {
                    ForEach(visiblePoints) { point in
                        AreaMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [tint.opacity(0.24), tint.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .foregroundStyle(tint)
                    }

                    if let active = activePoint {
                        RuleMark(x: .value("Selected", active.date))
                            .foregroundStyle(.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        PointMark(
                            x: .value("Date", active.date),
                            y: .value("Value", active.value)
                        )
                        .foregroundStyle(tint)
                        .symbolSize(64)
                    }
                }
                .chartXSelection(value: $selectedDate)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks(position: .leading) { val in
                        AxisGridLine()
                        AxisValueLabel {
                            if let num = val.as(Double.self) {
                                Text(compactCurrency(num))
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }
                .frame(height: 210)
                .accessibilityLabel("\(title) trend chart")

                Text("Drag along the chart to inspect a specific date.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func compactCurrency(_ value: Double) -> String {
        let absVal = abs(value)
        let sign = value < 0 ? "-" : ""
        if absVal >= 1_000_000 {
            return String(format: "%@$%.1fM", sign, absVal / 1_000_000)
        }
        if absVal >= 1_000 {
            return String(format: "%@$%.1fk", sign, absVal / 1_000)
        }
        return String(format: "%@$%.0f", sign, absVal)
    }
}

struct ExpenseBreakdownSection: View {
    let rows: [CategoryBreakdownRow]
    var emptyMessage: String = "No expense transactions recorded yet."

    private let palette: [Color] = [
        .blue, .teal, .orange, .pink, .purple, .indigo, .green, .mint, .red, .brown
    ]

    private var totalExpenses: Double {
        rows.reduce(0) { $0 + $1.totalAmount }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if rows.isEmpty {
                ContentUnavailableView(
                    "No Expenses",
                    systemImage: "chart.pie",
                    description: Text(emptyMessage)
                )
                .frame(minHeight: 200)
            } else {
                VStack(spacing: 12) {
                    ZStack {
                        Chart(Array(rows.enumerated()), id: \.element.id) { index, row in
                            SectorMark(
                                angle: .value("Amount", row.totalAmount),
                                innerRadius: .ratio(0.58),
                                angularInset: 1.5
                            )
                            .cornerRadius(4)
                            .foregroundStyle(color(for: index))
                        }
                        .frame(height: 210)

                        VStack(spacing: 2) {
                            Text("Total Spend")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(Formatters.currency(totalExpenses))
                                .font(.headline.monospacedDigit())
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(color(for: index))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name)
                                    .font(.subheadline.weight(.medium))
                                Text("\(row.recordCount) transaction\(row.recordCount == 1 ? "" : "s")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Formatters.currency(row.totalAmount))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                Text(String(format: "%.1f%%", row.sharePercentage))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if index < rows.count - 1 {
                            Divider().padding(.leading, 34)
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func color(for index: Int) -> Color {
        palette[index % palette.count]
    }
}
