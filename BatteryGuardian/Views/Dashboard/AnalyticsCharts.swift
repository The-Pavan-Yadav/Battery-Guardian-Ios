import Charts
import SwiftUI

struct HistoricalPercentageChartCard: View {
    let points: [ChartPoint<Int>]
    let range: AnalyticsTimeRange

    @State private var selectedDate: Date?

    private var selectedPoint: ChartPoint<Int>? {
        nearestPoint(in: points, to: selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Battery Percentage History")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    if let selectedPoint {
                        Text("\(selectedPoint.value)% · \(selectedPoint.chargingState.displayText) · \(selectedPoint.timestamp, format: timestampFormat(for: range))")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.accent)
                    } else {
                        Text(points.isEmpty ? "No percentage records in this range" : "\(points.count) recorded samples · hover chart to inspect")
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }

                Spacer()
            }

            if points.isEmpty {
                AnalyticsEmptyState(
                    symbolName: "chart.xyaxis.line",
                    title: "No Data Yet",
                    message: "Battery percentage history will appear here as real readings are recorded."
                )
                .frame(height: 196)
            } else {
                let singlePointSegments = singlePointSegmentSet(in: points)

                Chart {
                    ForEach(points) { point in
                        if singlePointSegments.contains(point.segmentID) {
                            PointMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Percentage", point.value)
                            )
                            .symbolSize(44)
                            .foregroundStyle(DashboardTheme.accent)
                        } else {
                            AreaMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Percentage", point.value),
                                series: .value("Segment", point.segmentID)
                            )
                            .interpolationMethod(.linear)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        DashboardTheme.accent.opacity(0.22),
                                        DashboardTheme.accent.opacity(0.01)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Percentage", point.value),
                                series: .value("Segment", point.segmentID)
                            )
                            .interpolationMethod(.linear)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .foregroundStyle(DashboardTheme.accent)
                        }
                    }

                    if let selectedPoint {
                        RuleMark(x: .value("Selected", selectedPoint.timestamp))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.28))

                        PointMark(
                            x: .value("Time", selectedPoint.timestamp),
                            y: .value("Percentage", selectedPoint.value)
                        )
                        .symbolSize(68)
                        .foregroundStyle(DashboardTheme.accent)
                    }
                }
                .chartXSelection(value: $selectedDate)
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                            .foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let intVal = value.as(Int.self) {
                                Text("\(intVal)%")
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(DashboardTheme.textTertiary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) {
                        AxisValueLabel(format: axisDateFormat(for: range))
                            .font(.system(size: 10.5))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
                .frame(height: 196)
            }
        }
        .dashboardCard(padding: 18)
    }
}

struct HistoricalPowerChartCard: View {
    let points: [ChartPoint<Double>]
    let range: AnalyticsTimeRange

    @State private var selectedDate: Date?

    private var selectedPoint: ChartPoint<Double>? {
        nearestPoint(in: points, to: selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Power Consumption History")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    if let selectedPoint {
                        Text("\(formatWatts(selectedPoint.value)) · \(selectedPoint.chargingState.displayText) · \(selectedPoint.timestamp, format: timestampFormat(for: range))")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.accent)
                    } else {
                        Text(points.isEmpty ? "No wattage records in this range" : "\(points.count) samples · positive charges, negative discharges")
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }

                Spacer()
            }

            if points.isEmpty {
                AnalyticsEmptyState(
                    symbolName: "bolt.horizontal",
                    title: "Unavailable",
                    message: "Net battery wattage readings are not yet recorded for this time range."
                )
                .frame(height: 196)
            } else {
                let singlePointSegments = singlePointSegmentSet(in: points)
                let maxMagnitude = max(points.map { abs($0.value) }.max() ?? 5.0, 5.0)
                let paddedLimit = (maxMagnitude * 1.2).rounded(.up)

                Chart {
                    RuleMark(y: .value("Zero", 0))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Color.white.opacity(0.18))

                    ForEach(points) { point in
                        if singlePointSegments.contains(point.segmentID) {
                            PointMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Watts", point.value)
                            )
                            .symbolSize(44)
                            .foregroundStyle(DashboardTheme.accent)
                        } else {
                            LineMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Watts", point.value),
                                series: .value("Segment", point.segmentID)
                            )
                            .interpolationMethod(.linear)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .foregroundStyle(DashboardTheme.accent)
                        }
                    }

                    if let selectedPoint {
                        RuleMark(x: .value("Selected", selectedPoint.timestamp))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.28))

                        PointMark(
                            x: .value("Time", selectedPoint.timestamp),
                            y: .value("Watts", selectedPoint.value)
                        )
                        .symbolSize(68)
                        .foregroundStyle(DashboardTheme.accent)
                    }
                }
                .chartXSelection(value: $selectedDate)
                .chartYScale(domain: -paddedLimit...paddedLimit)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                            .foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let doubleVal = value.as(Double.self) {
                                Text(String(format: "%.0f W", doubleVal))
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(DashboardTheme.textTertiary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) {
                        AxisValueLabel(format: axisDateFormat(for: range))
                            .font(.system(size: 10.5))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
                .frame(height: 196)
            }
        }
        .dashboardCard(padding: 18)
    }

    private func formatWatts(_ watts: Double) -> String {
        if abs(watts) < 0.05 { return "0.0 W" }
        return String(format: "%+.1f W", watts)
    }
}

struct HistoricalHealthTrendChartCard: View {
    enum Mode: String, CaseIterable, Identifiable {
        case health = "Health %"
        case capacity = "Capacity (mAh)"

        var id: String { rawValue }
    }

    let healthPoints: [ChartPoint<Int>]
    let capacityPoints: [ChartPoint<Int>]
    let range: AnalyticsTimeRange

    @State private var mode: Mode = .health
    @State private var selectedDate: Date?

    private var activePoints: [ChartPoint<Int>] {
        mode == .health ? healthPoints : capacityPoints
    }

    private var selectedPoint: ChartPoint<Int>? {
        nearestPoint(in: activePoints, to: selectedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Battery Health Trends")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    if let selectedPoint {
                        let unitSuffix = mode == .health ? "%" : " mAh"
                        Text("\(selectedPoint.value)\(unitSuffix) · \(selectedPoint.timestamp, format: timestampFormat(for: range))")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.accent)
                    } else {
                        Text(activePoints.isEmpty ? "No comparable health records in this range" : "\(activePoints.count) recorded samples · hover chart to inspect")
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(Mode.allCases) { item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                mode = item
                                selectedDate = nil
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

            if activePoints.isEmpty {
                AnalyticsEmptyState(
                    symbolName: "heart.text.square",
                    title: "Unavailable",
                    message: "Health and capacity trends require valid comparable mAh readings from macOS."
                )
                .frame(height: 184)
            } else {
                let singlePointSegments = singlePointSegmentSet(in: activePoints)
                let minValue = activePoints.map(\.value).min() ?? 0
                let maxValue = activePoints.map(\.value).max() ?? 100
                let domain: ClosedRange<Int> = mode == .health
                    ? max(0, minValue - 5)...min(100, max(maxValue + 2, 100))
                    : max(0, minValue - 200)...(maxValue + 200)

                Chart {
                    ForEach(activePoints) { point in
                        if singlePointSegments.contains(point.segmentID) {
                            PointMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Value", point.value)
                            )
                            .symbolSize(44)
                            .foregroundStyle(DashboardTheme.accent)
                        } else {
                            LineMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Value", point.value),
                                series: .value("Segment", point.segmentID)
                            )
                            .interpolationMethod(.linear)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .foregroundStyle(DashboardTheme.accent)
                        }
                    }

                    if let selectedPoint {
                        RuleMark(x: .value("Selected", selectedPoint.timestamp))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.28))

                        PointMark(
                            x: .value("Time", selectedPoint.timestamp),
                            y: .value("Value", selectedPoint.value)
                        )
                        .symbolSize(68)
                        .foregroundStyle(DashboardTheme.accent)
                    }
                }
                .chartXSelection(value: $selectedDate)
                .chartYScale(domain: domain)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                            .foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let intVal = value.as(Int.self) {
                                Text(mode == .health ? "\(intVal)%" : "\(intVal)")
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(DashboardTheme.textTertiary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) {
                        AxisValueLabel(format: axisDateFormat(for: range))
                            .font(.system(size: 10.5))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
                .frame(height: 184)
            }
        }
        .dashboardCard(padding: 18)
    }
}

struct AnalyticsEmptyState: View {
    let symbolName: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbolName)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(DashboardTheme.textTertiary)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DashboardTheme.textSecondary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(DashboardTheme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private func nearestPoint<V: Equatable & Sendable>(
    in points: [ChartPoint<V>],
    to targetDate: Date?
) -> ChartPoint<V>? {
    guard let targetDate, !points.isEmpty else { return nil }
    var low = 0
    var high = points.count - 1
    while low < high {
        let mid = (low + high) / 2
        if points[mid].timestamp < targetDate {
            low = mid + 1
        } else {
            high = mid
        }
    }
    if low > 0 {
        let prevDiff = abs(points[low - 1].timestamp.timeIntervalSince(targetDate))
        let currDiff = abs(points[low].timestamp.timeIntervalSince(targetDate))
        return prevDiff <= currDiff ? points[low - 1] : points[low]
    }
    return points[low]
}

private func singlePointSegmentSet<V: Equatable & Sendable>(in points: [ChartPoint<V>]) -> Set<Int> {
    var counts: [Int: Int] = [:]
    for point in points {
        counts[point.segmentID, default: 0] += 1
    }
    return Set(counts.filter { $0.value <= 1 }.map(\.key))
}

private func axisDateFormat(for range: AnalyticsTimeRange) -> Date.FormatStyle {
    switch range {
    case .oneHour, .twentyFourHours:
        return .dateTime.hour().minute()
    case .sevenDays, .thirtyDays:
        return .dateTime.month(.abbreviated).day()
    }
}

private func timestampFormat(for range: AnalyticsTimeRange) -> Date.FormatStyle {
    switch range {
    case .oneHour, .twentyFourHours:
        return .dateTime.hour().minute().second()
    case .sevenDays, .thirtyDays:
        return .dateTime.month(.abbreviated).day().hour().minute()
    }
}
