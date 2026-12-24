import Charts
import SwiftUI

struct ChargingPowerChartView: View {
    let samples: [BatterySample]
    let currentWattsText: String
    let minWatts: Double?
    let maxWatts: Double?
    let tintColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            powerChart
                .frame(height: 204)
        }
        .dashboardCard(padding: 18)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("Live Charging Power")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    Circle()
                        .fill(samples.isEmpty ? DashboardTheme.textTertiary : tintColor)
                        .frame(width: 6, height: 6)
                }

                Text(statusCaption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .monospacedDigit()
            }

            Spacer()

            if !samples.isEmpty {
                HStack(spacing: 12) {
                    summaryChip(label: "Min", value: formattedWatts(minWatts))
                    summaryChip(label: "Max", value: formattedWatts(maxWatts))
                    summaryChip(label: "Now", value: currentWattsText)
                }
            }
        }
    }

    private var statusCaption: String {
        if samples.isEmpty {
            return "Unavailable · waiting for live wattage sensor data"
        }
        if samples.count == 1 {
            return "1 live sample recorded · collecting every 10s"
        }
        return "\(samples.count) live samples · positive charges, negative discharges"
    }

    private func summaryChip(label: String, value: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DashboardTheme.textTertiary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DashboardTheme.textSecondary)
        }
    }

    @ViewBuilder
    private var powerChart: some View {
        let points = samples.compactMap { sample -> (Date, Double)? in
            guard let watts = sample.netPowerWatts else { return nil }
            return (sample.timestamp, watts)
        }

        if points.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "bolt.horizontal")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(DashboardTheme.textTertiary)
                Text("Unavailable")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DashboardTheme.textSecondary)
                Text("Live wattage sensor data is unavailable on this Mac.")
                    .font(.system(size: 12))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let maxMagnitude = max(points.map { abs($0.1) }.max() ?? 5.0, 5.0)
            let paddedLimit = (maxMagnitude * 1.2).rounded(.up)

            Chart {
                RuleMark(y: .value("Zero", 0))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.white.opacity(0.18))

                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    if points.count >= 2 {
                        AreaMark(
                            x: .value("Time", point.0),
                            y: .value("Power", point.1)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    tintColor.opacity(0.24),
                                    tintColor.opacity(0.02)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Time", point.0),
                            y: .value("Power", point.1)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .foregroundStyle(tintColor)
                    } else {
                        PointMark(
                            x: .value("Time", point.0),
                            y: .value("Power", point.1)
                        )
                        .symbolSize(56)
                        .foregroundStyle(tintColor)
                    }
                }
            }
            .chartYScale(domain: -paddedLimit...paddedLimit)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                        .foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel {
                        if let doubleValue = value.as(Double.self) {
                            Text(String(format: "%.0f W", doubleValue))
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundStyle(DashboardTheme.textTertiary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) {
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .font(.system(size: 10.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
        }
    }

    private func formattedWatts(_ watts: Double?) -> String {
        guard let watts else { return "--" }
        if abs(watts) < 0.05 { return "0.0 W" }
        return String(format: "%+.1f W", watts)
    }
}
