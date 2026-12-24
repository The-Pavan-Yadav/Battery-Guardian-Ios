import SwiftUI

struct AnalyticsView: View {
    @Bindable var viewModel: BatteryMenuBarViewModel

    private var summary: BatteryAnalyticsSummary {
        viewModel.analyticsSummary
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let storageError = viewModel.storageErrorMessage {
                    errorBanner(message: storageError)
                }

                // Summary KPIs
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Charging Session Duration",
                        value: BatteryAnalyticsCalculator.formatDuration(summary.totalChargingDuration),
                        subtitle: chargingDurationSubtitle,
                        symbolName: "clock.badge.checkmark",
                        iconColor: DashboardTheme.accent
                    )

                    MetricCardView(
                        title: "Average Discharge Rate",
                        value: averageDischargeText,
                        subtitle: averageDischargeSubtitle,
                        symbolName: "arrow.down.forward.circle",
                        iconColor: DashboardTheme.warning
                    )

                    MetricCardView(
                        title: "Peak Charging Power",
                        value: formatSignedWatts(summary.peakChargingWatts),
                        subtitle: summary.peakChargingWatts != nil ? "Highest observed input" : "No charging power recorded",
                        symbolName: "arrow.up.right.circle.fill",
                        valueColor: summary.peakChargingWatts != nil ? DashboardTheme.accent : DashboardTheme.textTertiary,
                        iconColor: DashboardTheme.accent
                    )

                    MetricCardView(
                        title: "Peak Discharging Power",
                        value: formatSignedWatts(summary.peakDischargingWatts),
                        subtitle: summary.peakDischargingWatts != nil ? "Highest observed draw" : "No discharge power recorded",
                        symbolName: "arrow.down.right.circle.fill",
                        iconColor: DashboardTheme.warning
                    )
                }

                HistoricalPercentageChartCard(
                    points: summary.percentagePoints,
                    range: viewModel.analyticsRange
                )

                HistoricalPowerChartCard(
                    points: summary.powerPoints,
                    range: viewModel.analyticsRange
                )

                HistoricalHealthTrendChartCard(
                    healthPoints: summary.healthPoints,
                    capacityPoints: summary.capacityPoints,
                    range: viewModel.analyticsRange
                )

                sessionsHistoryCard

                Text("Stored locally in SQLite with automatic retention pruning. Sleep/wake boundaries and missing intervals are never interpolated or filled with estimated readings.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .padding(.horizontal, 2)
            }
            .padding(24)
        }
        .background(DashboardTheme.background)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Analytics")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text(subtitleText)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            Spacer()

            timeRangePicker
        }
    }

    private var subtitleText: String {
        let base = "\(viewModel.analyticsRange.description) · \(summary.recordCount) record\(summary.recordCount == 1 ? "" : "s")"
        if summary.gapCount > 0 {
            return "\(base) · \(summary.gapCount) gap\(summary.gapCount == 1 ? "" : "s") detected"
        }
        return base
    }

    private var timeRangePicker: some View {
        HStack(spacing: 4) {
            ForEach(AnalyticsTimeRange.allCases) { range in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.analyticsRange = range
                    }
                } label: {
                    Text(range.title)
                        .font(.system(size: 12, weight: viewModel.analyticsRange == range ? .semibold : .medium))
                        .foregroundStyle(viewModel.analyticsRange == range ? DashboardTheme.textPrimary : DashboardTheme.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(viewModel.analyticsRange == range ? DashboardTheme.elevatedBackground : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show \(range.description)")
                .accessibilityAddTraits(viewModel.analyticsRange == range ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DashboardTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                )
        )
    }

    private var sessionsHistoryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Charging & Discharging History")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Continuous recorded sessions separated by state changes and sleep/wake events")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                Spacer()

                if !summary.sessions.isEmpty {
                    Text("\(summary.sessions.count) session\(summary.sessions.count == 1 ? "" : "s")")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }

            if summary.sessions.isEmpty {
                AnalyticsEmptyState(
                    symbolName: "arrow.left.arrow.right",
                    title: "No Sessions Recorded",
                    message: "Charging and discharging sessions appear once at least two consecutive readings share the same power state."
                )
                .frame(height: 120)
            } else {
                VStack(spacing: 8) {
                    ForEach(summary.sessions.prefix(20)) { session in
                        sessionRow(session)
                    }
                }
            }
        }
        .dashboardCard(padding: 18)
    }

    private func sessionRow(_ session: PowerSessionRecord) -> some View {
        let isCharging = session.kind == .charging
        let accent = isCharging ? DashboardTheme.accent : DashboardTheme.warning

        return HStack(spacing: 10) {
            Image(systemName: isCharging ? "bolt.fill" : "battery.50percent")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(session.kind.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("\(session.startDate, format: .dateTime.month(.abbreviated).day().hour().minute()) → \(session.endDate, format: .dateTime.hour().minute())")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 6)

            if let startPct = session.startPercentage, let endPct = session.endPercentage {
                Text("\(startPct)% → \(endPct)%")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .lineLimit(1)
            }

            if let avgWatts = session.averagePowerWatts {
                Text(formatSignedWatts(avgWatts))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isCharging ? DashboardTheme.accent : DashboardTheme.textSecondary)
                    .frame(width: 62, alignment: .trailing)
                    .lineLimit(1)
            }

            Text(session.formattedDuration)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DashboardTheme.textPrimary)
                .frame(width: 56, alignment: .trailing)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DashboardTheme.background)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                )
        )
    }

    private var chargingDurationSubtitle: String {
        guard let avg = summary.averageChargingSessionDuration else {
            return "No continuous charging sessions"
        }
        return "Avg \(BatteryAnalyticsCalculator.formatDuration(avg)) per session"
    }

    private var averageDischargeText: String {
        if let watts = summary.averageDischargeWatts {
            return String(format: "%.1f W", watts)
        }
        if let pctPerHour = summary.averageDischargePercentPerHour {
            return String(format: "%.1f%%/h", pctPerHour)
        }
        return "Unavailable"
    }

    private var averageDischargeSubtitle: String {
        if summary.averageDischargeWatts != nil, let pctPerHour = summary.averageDischargePercentPerHour {
            return String(format: "Avg draw · %.1f%%/h drop", pctPerHour)
        }
        if summary.averageDischargeWatts != nil {
            return "Average negative wattage"
        }
        if summary.averageDischargePercentPerHour != nil {
            return "From continuous discharge sessions"
        }
        return "No discharge data recorded"
    }

    private func formatSignedWatts(_ watts: Double?) -> String {
        guard let watts else { return "Unavailable" }
        if abs(watts) < 0.05 { return "0.0 W" }
        return String(format: "%+.1f W", watts)
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DashboardTheme.warning)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(DashboardTheme.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DashboardTheme.warning.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(DashboardTheme.warning.opacity(0.20), lineWidth: 1)
                )
        )
    }
}
