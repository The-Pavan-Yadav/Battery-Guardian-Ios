import SwiftUI

struct OverviewView: View {
    let viewModel: BatteryMenuBarViewModel

    private var tintColor: Color {
        DashboardTheme.statusColor(for: viewModel.status)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let errorMessage = viewModel.errorMessage {
                    unavailableBanner(message: errorMessage)
                }

                heroCard

                // Row 1: 3 balanced cards
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Net Battery Power",
                        value: viewModel.netPowerText,
                        subtitle: viewModel.netPowerSubtitle,
                        symbolName: "bolt.horizontal.fill",
                        valueColor: netPowerColor,
                        iconColor: netPowerColor == DashboardTheme.textPrimary ? DashboardTheme.accent : netPowerColor
                    )

                    MetricCardView(
                        title: "Charger Connection",
                        value: viewModel.chargerStatusText,
                        subtitle: viewModel.chargerSubtitle,
                        symbolName: viewModel.status?.isChargerConnected == true ? "powerplug.fill" : "powerplug",
                        iconColor: viewModel.status?.isChargerConnected == true ? DashboardTheme.accent : DashboardTheme.textSecondary
                    )

                    MetricCardView(
                        title: "Battery Health",
                        value: viewModel.healthPercentageText,
                        subtitle: viewModel.healthSubtitle,
                        symbolName: "heart.fill",
                        iconColor: healthColor
                    )
                }

                // Row 2: 2 balanced cards for time estimates
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Estimated Remaining Runtime",
                        value: viewModel.timeToEmptyText,
                        subtitle: viewModel.timeToEmptySubtitle,
                        symbolName: "clock.fill",
                        iconColor: DashboardTheme.accent
                    )

                    MetricCardView(
                        title: "Estimated Time Until Full",
                        value: viewModel.timeToFullText,
                        subtitle: viewModel.timeToFullSubtitle,
                        symbolName: "timer",
                        iconColor: DashboardTheme.accent
                    )
                }

                LiveBatteryChartView(
                    samples: viewModel.liveSamples,
                    hasPercentageData: viewModel.hasChartablePercentageData,
                    hasPowerData: viewModel.hasChartablePowerData
                )
            }
            .padding(24)
        }
        .background(DashboardTheme.background)
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Overview")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(DashboardTheme.textPrimary)

                if let status = viewModel.status {
                    Text("Last updated \(status.lastUpdated, format: .dateTime.hour().minute().second())")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(DashboardTheme.textTertiary)
                } else {
                    Text("Waiting for internal battery telemetry")
                        .font(.system(size: 12))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(DashboardTheme.accent)
                    .frame(width: 6, height: 6)
                Text("Offline · Read-Only")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(DashboardTheme.cardBackground)
                    .overlay(
                        Capsule()
                            .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                    )
            )
        }
    }

    private var heroCard: some View {
        HStack(spacing: 32) {
            AnimatedBatteryView(
                percentage: viewModel.status?.percentage,
                chargingState: viewModel.status?.chargingState ?? .unknown,
                tintColor: tintColor
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("Current Charge")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(viewModel.status?.percentage != nil ? viewModel.menuBarPercentageText : "Unavailable")
                        .font(.system(size: viewModel.status?.percentage != nil ? 54 : 34, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(viewModel.status?.percentage != nil ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)
                        .contentTransition(.numericText())
                }

                HStack(spacing: 10) {
                    statusPill

                    Text(viewModel.powerSourceText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }

            Spacer(minLength: 0)
        }
        .dashboardCard(padding: 26)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(viewModel.accessibilitySummary)
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tintColor)
                .frame(width: 7, height: 7)
            Text(viewModel.chargingStatusText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.status != nil ? tintColor : DashboardTheme.textTertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(tintColor.opacity(0.12))
        )
    }

    private func unavailableBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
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

    private var netPowerColor: Color {
        guard let watts = viewModel.status?.netPowerWatts else {
            return DashboardTheme.textTertiary
        }
        if watts > 0.05 {
            return DashboardTheme.accent
        }
        return DashboardTheme.textPrimary
    }

    private var healthColor: Color {
        guard let health = viewModel.status?.healthPercentage else {
            return DashboardTheme.textTertiary
        }
        if health >= 80 {
            return DashboardTheme.accent
        }
        if health >= 60 {
            return DashboardTheme.warning
        }
        return DashboardTheme.critical
    }
}
