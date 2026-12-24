import SwiftUI

struct ChargingView: View {
    let viewModel: BatteryMenuBarViewModel

    private var flowColor: Color {
        switch viewModel.powerFlowDirection {
        case .intoBattery:
            return DashboardTheme.accent
        case .fromBattery:
            if let pct = viewModel.status?.percentage, pct <= 20 {
                return pct <= 10 ? DashboardTheme.critical : DashboardTheme.warning
            }
            return DashboardTheme.textPrimary
        case .idle:
            return DashboardTheme.accent.opacity(0.85)
        case .unavailable:
            return DashboardTheme.textTertiary
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let errorMessage = viewModel.errorMessage {
                    unavailableBanner(message: errorMessage)
                }

                heroCard

                // Explicitly distinguish adapter rated wattage vs. actual net battery power
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Connected Power Adapter",
                        value: viewModel.adapterWattsText,
                        subtitle: viewModel.adapterWattsSubtitle,
                        symbolName: viewModel.status?.isChargerConnected == true ? "powerplug.fill" : "powerplug",
                        iconColor: viewModel.status?.isChargerConnected == true ? DashboardTheme.accent : DashboardTheme.textSecondary
                    )

                    MetricCardView(
                        title: "Actual Net Battery Power",
                        value: viewModel.netPowerText,
                        subtitle: viewModel.netPowerSubtitle,
                        symbolName: "bolt.horizontal.fill",
                        valueColor: viewModel.status?.netPowerWatts != nil ? (viewModel.powerFlowDirection == .intoBattery ? DashboardTheme.accent : DashboardTheme.textPrimary) : DashboardTheme.textTertiary,
                        iconColor: flowColor
                    )
                }

                // Electrical telemetry & time to full
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3),
                    spacing: 14
                ) {
                    MetricCardView(
                        title: "Voltage",
                        value: viewModel.voltageText,
                        subtitle: viewModel.voltageSubtitle,
                        symbolName: "waveform.path.ecg",
                        iconColor: DashboardTheme.accent
                    )

                    MetricCardView(
                        title: "Amperage",
                        value: viewModel.amperageText,
                        subtitle: viewModel.amperageSubtitle,
                        symbolName: "arrow.left.arrow.right",
                        iconColor: flowColor
                    )

                    MetricCardView(
                        title: "Estimated Time Until Full",
                        value: viewModel.timeToFullText,
                        subtitle: viewModel.timeToFullSubtitle,
                        symbolName: "timer",
                        iconColor: DashboardTheme.accent
                    )
                }

                ChargingPowerChartView(
                    samples: viewModel.powerSamples,
                    currentWattsText: viewModel.netPowerText,
                    minWatts: viewModel.minPowerWatts,
                    maxWatts: viewModel.maxPowerWatts,
                    tintColor: DashboardTheme.accent
                )

                Text("Adapter wattage is the charger's maximum rated supply; actual net battery power reflects power entering (+) or leaving (−) the battery cells. Read-only monitoring with no charging limits or controls.")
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
                Text("Charging")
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
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Charging Status")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)

                Text(viewModel.chargingStatusText)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(viewModel.status != nil ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)

                HStack(spacing: 10) {
                    directionPill

                    if viewModel.status != nil {
                        Text(viewModel.powerFlowDirection.routeDescription)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }

            Spacer(minLength: 16)

            PowerDirectionView(
                direction: viewModel.powerFlowDirection,
                tintColor: flowColor
            )
        }
        .dashboardCard(padding: 24)
    }

    private var directionPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(flowColor)
                .frame(width: 7, height: 7)
            Text(viewModel.powerFlowDirection.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.powerFlowDirection != .unavailable ? flowColor : DashboardTheme.textTertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(flowColor.opacity(0.12))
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
}
