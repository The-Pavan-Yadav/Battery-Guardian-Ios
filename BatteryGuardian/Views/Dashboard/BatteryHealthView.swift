import SwiftUI

struct BatteryHealthView: View {
    let viewModel: BatteryMenuBarViewModel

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

    private var conditionColor: Color {
        guard let condition = viewModel.status?.batteryCondition?.lowercased() else {
            return DashboardTheme.textTertiary
        }
        if condition.contains("normal") || condition.contains("good") {
            return DashboardTheme.accent
        }
        if condition.contains("fair") {
            return DashboardTheme.warning
        }
        if condition.contains("poor") || condition.contains("service") || condition.contains("check") || condition.contains("replace") {
            return DashboardTheme.critical
        }
        return DashboardTheme.textSecondary
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let errorMessage = viewModel.errorMessage {
                    unavailableBanner(message: errorMessage)
                }

                heroCard

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Design Capacity",
                        value: viewModel.designCapacityText,
                        subtitle: viewModel.designCapacitySubtitle,
                        symbolName: "battery.100percent",
                        iconColor: DashboardTheme.textSecondary
                    )

                    MetricCardView(
                        title: "Full Charge Capacity",
                        value: viewModel.fullChargeCapacityText,
                        subtitle: viewModel.fullChargeCapacitySubtitle,
                        symbolName: "battery.75percent",
                        iconColor: healthColor
                    )

                    MetricCardView(
                        title: "Battery Degradation",
                        value: viewModel.degradationPercentageText,
                        subtitle: viewModel.degradationSubtitle,
                        symbolName: "arrow.down.right",
                        iconColor: degradationColor
                    )

                    MetricCardView(
                        title: "Cycle Count",
                        value: viewModel.cycleCountText,
                        subtitle: viewModel.cycleCountSubtitle,
                        symbolName: "arrow.triangle.2.circlepath",
                        iconColor: DashboardTheme.accent
                    )

                    MetricCardView(
                        title: "Battery Condition",
                        value: viewModel.batteryConditionText,
                        subtitle: viewModel.batteryConditionSubtitle,
                        symbolName: "checkmark.shield",
                        valueColor: viewModel.status?.batteryCondition != nil ? conditionColor : DashboardTheme.textTertiary,
                        iconColor: conditionColor
                    )

                    MetricCardView(
                        title: "Battery Temperature",
                        value: viewModel.temperatureText,
                        subtitle: viewModel.temperatureSubtitle,
                        symbolName: "thermometer.medium",
                        iconColor: temperatureColor
                    )
                }

                CapacityComparisonCard(
                    status: viewModel.status,
                    tintColor: healthColor
                )

                Text("Health and degradation are calculated only when valid, comparable design and full charge capacities (mAh) are reported by macOS.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .padding(.horizontal, 2)
            }
            .padding(24)
        }
        .background(DashboardTheme.background)
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Battery Health")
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

            offlineBadge
        }
    }

    private var heroCard: some View {
        HStack(spacing: 30) {
            HealthRingView(
                healthPercentage: viewModel.status?.healthPercentage,
                tintColor: healthColor
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("Battery Capacity Health")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)

                Text(viewModel.healthPercentageText)
                    .font(.system(size: viewModel.status?.healthPercentage != nil ? 48 : 32, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(viewModel.status?.healthPercentage != nil ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)
                    .contentTransition(.numericText())

                HStack(spacing: 10) {
                    conditionPill

                    if let status = viewModel.status, status.degradationPercentage != nil {
                        Text("\(viewModel.degradationPercentageText) degraded")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .dashboardCard(padding: 26)
    }

    private var conditionPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(conditionColor)
                .frame(width: 7, height: 7)
            Text(viewModel.batteryConditionText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.status?.batteryCondition != nil ? conditionColor : DashboardTheme.textTertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(conditionColor.opacity(0.12))
        )
    }

    private var offlineBadge: some View {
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

    private var degradationColor: Color {
        guard let deg = viewModel.status?.degradationPercentage else {
            return DashboardTheme.textTertiary
        }
        if deg <= 20.0 {
            return DashboardTheme.accent
        }
        if deg <= 40.0 {
            return DashboardTheme.warning
        }
        return DashboardTheme.critical
    }

    private var temperatureColor: Color {
        guard let temp = viewModel.status?.temperatureCelsius else {
            return DashboardTheme.textTertiary
        }
        if temp >= 45.0 {
            return DashboardTheme.critical
        }
        if temp >= 38.0 {
            return DashboardTheme.warning
        }
        return DashboardTheme.accent
    }
}
