import Charts
import SwiftUI

struct LiveBatteryChartView: View {
    enum ChartMode: String, CaseIterable, Identifiable {
        case percentage = "Battery %"
        case power = "Power (W)"

        var id: String { rawValue }
    }

    let samples: [BatterySample]
    let hasPercentageData: Bool
    let hasPowerData: Bool

    @State private var mode: ChartMode = .percentage

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Group {
                switch mode {
                case .percentage:
                    percentageChart
                case .power:
                    powerChart
                }
            }
            .frame(height: 196)
        }
        .dashboardCard(padding: 18)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("Live Battery Graph")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    Circle()
                        .fill(hasAnyDataForMode ? DashboardTheme.accent : DashboardTheme.textTertiary)
                        .frame(width: 6, height: 6)
                }

                Text(statusCaption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .monospacedDigit()
            }

            Spacer()

            HStack(spacing: 4) {
                ForEach(ChartMode.allCases) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            mode = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 11.5, weight: mode == item ? .semibold : .medium))
                            .foregroundStyle(mode == item ? DashboardTheme.textPrimary : DashboardTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(mode == item ? DashboardTheme.elevatedBackground : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DashboardTheme.background)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                    )
            )
        }
    }

    private var hasAnyDataForMode: Bool {
        switch mode {
        case .percentage:
            return hasPercentageData
        case .power:
            return hasPowerData
        }
    }

    private var statusCaption: String {
        let count = samplesForCurrentModeCount
        guard count > 0 else {
            return "Unavailable · waiting for live sensor data"
        }
        if count == 1 {
            return "1 live sample recorded · collecting every 10s"
        }
        return "\(count) live samples this session"
    }

    private var samplesForCurrentModeCount: Int {
        switch mode {
        case .percentage:
            return samples.filter { $0.percentage != nil }.count
        case .power:
            return samples.filter { $0.netPowerWatts != nil }.count
        }
    }

    @ViewBuilder
    private var percentageChart: some View {
        let points = samples.compactMap { sample -> (Date, Int)? in
            guard let percentage = sample.percentage else { return nil }
            return (sample.timestamp, percentage)
        }

        if points.isEmpty {
            emptyState(message: "Battery percentage data is currently unavailable.")
        } else {
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    if points.count >= 2 {
                        AreaMark(
                            x: .value("Time", point.0),
                            y: .value("Charge", point.1)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    DashboardTheme.accent.opacity(0.24),
                                    DashboardTheme.accent.opacity(0.01)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Time", point.0),
                            y: .value("Charge", point.1)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .foregroundStyle(DashboardTheme.accent)
                    } else {
                        PointMark(
                            x: .value("Time", point.0),
                            y: .value("Charge", point.1)
                        )
                        .symbolSize(56)
                        .foregroundStyle(DashboardTheme.accent)
                    }
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                        .foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel {
                        if let intValue = value.as(Int.self) {
                            Text("\(intValue)%")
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

    @ViewBuilder
    private var powerChart: some View {
        let points = samples.compactMap { sample -> (Date, Double)? in
            guard let watts = sample.netPowerWatts else { return nil }
            return (sample.timestamp, watts)
        }

        if points.isEmpty {
            emptyState(message: "Live wattage sensor data is unavailable on this Mac.")
        } else {
            let maxMagnitude = max(points.map { abs($0.1) }.max() ?? 5.0, 5.0)
            let paddedLimit = (maxMagnitude * 1.2).rounded(.up)

            Chart {
                RuleMark(y: .value("Zero", 0))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.white.opacity(0.16))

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
                                    DashboardTheme.accent.opacity(0.20),
                                    DashboardTheme.accent.opacity(0.02)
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
                        .foregroundStyle(DashboardTheme.accent)
                    } else {
                        PointMark(
                            x: .value("Time", point.0),
                            y: .value("Power", point.1)
                        )
                        .symbolSize(56)
                        .foregroundStyle(DashboardTheme.accent)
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

    private func emptyState(message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(DashboardTheme.textTertiary)
            Text("Unavailable")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DashboardTheme.textSecondary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(DashboardTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
