import SwiftUI

struct CapacityComparisonCard: View {
    let status: BatteryStatus?
    let tintColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Capacity Comparison")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Current full charge capacity relative to original design capacity")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                Spacer()

                if let status, status.hasComparableCapacities {
                    Text("−\(status.formattedCapacityLoss)")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(DashboardTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.06))
                        )
                }
            }

            if let status,
               status.hasComparableCapacities,
               let design = status.designCapacityMAh,
               let full = status.fullChargeCapacityMAh {
                let ratio = min(max(Double(full) / Double(design), 0.0), 1.0)

                VStack(spacing: 14) {
                    comparisonBar(
                        label: "Design Capacity",
                        valueText: status.formattedDesignCapacity,
                        fraction: 1.0,
                        barColor: Color.white.opacity(0.24)
                    )

                    comparisonBar(
                        label: "Full Charge Capacity",
                        valueText: status.formattedFullChargeCapacity,
                        fraction: ratio,
                        barColor: tintColor
                    )
                }

                HStack {
                    Text("Computed health: \(status.formattedHealthPercentage)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .monospacedDigit()

                    Spacer()

                    Text("Degradation: \(status.formattedDegradationPercentage)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .monospacedDigit()
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(DashboardTheme.textTertiary)
                    Text("Unavailable")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Text("Comparable factory design and full charge capacity readings are not reported by macOS.")
                        .font(.system(size: 12))
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .dashboardCard(padding: 18)
    }

    private func comparisonBar(
        label: String,
        valueText: String,
        fraction: Double,
        barColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DashboardTheme.textPrimary)
            }

            GeometryReader { geometry in
                let targetWidth = max(geometry.size.width * fraction, fraction > 0 ? 8 : 0)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 10)

                    Capsule()
                        .fill(barColor)
                        .frame(width: targetWidth, height: 10)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: fraction)
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(valueText)")
    }
}
