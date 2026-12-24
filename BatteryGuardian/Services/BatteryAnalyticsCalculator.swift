import Foundation

enum BatteryAnalyticsCalculator {
    /// Computes analytics strictly from real historical records.
    /// Splits line segments and sessions across sleep/wake boundaries and missing-data gaps
    /// so charts and metrics never invent or interpolate across missing intervals.
    static func summarize(
        records: [HistoricalBatteryRecord],
        range: AnalyticsTimeRange,
        expectedSamplingInterval: TimeInterval
    ) -> BatteryAnalyticsSummary {
        let sorted = records.sorted {
            if $0.timestamp != $1.timestamp {
                return $0.timestamp < $1.timestamp
            }
            return ($0.id ?? 0) < ($1.id ?? 0)
        }

        let maxGap = max(expectedSamplingInterval * 3.0, 180.0)

        var percentagePoints: [ChartPoint<Int>] = []
        var powerPoints: [ChartPoint<Double>] = []
        var healthPoints: [ChartPoint<Int>] = []
        var capacityPoints: [ChartPoint<Int>] = []

        var segmentID = 0
        var gapCount = 0
        var previousTimestamp: Date?

        var sessions: [PowerSessionRecord] = []
        var activeKind: PowerSessionRecord.Kind?
        var activeStart: HistoricalBatteryRecord?
        var activeEnd: HistoricalBatteryRecord?
        var activePowerValues: [Double] = []
        var activeSampleCount = 0

        func closeActiveSession() {
            guard let kind = activeKind,
                  let start = activeStart,
                  let end = activeEnd,
                  activeSampleCount >= 2,
                  end.timestamp > start.timestamp else {
                activeKind = nil
                activeStart = nil
                activeEnd = nil
                activePowerValues.removeAll(keepingCapacity: true)
                activeSampleCount = 0
                return
            }

            let avgPower = activePowerValues.isEmpty
                ? nil
                : activePowerValues.reduce(0, +) / Double(activePowerValues.count)

            sessions.append(
                PowerSessionRecord(
                    id: "\(kind.rawValue)-\(start.timestampMilliseconds)-\(end.timestampMilliseconds)",
                    kind: kind,
                    startDate: start.timestamp,
                    endDate: end.timestamp,
                    startPercentage: start.percentage,
                    endPercentage: end.percentage,
                    averagePowerWatts: avgPower,
                    sampleCount: activeSampleCount
                )
            )

            activeKind = nil
            activeStart = nil
            activeEnd = nil
            activePowerValues.removeAll(keepingCapacity: true)
            activeSampleCount = 0
        }

        for (index, record) in sorted.enumerated() {
            let isGap: Bool
            if let previousTimestamp {
                isGap = record.timestamp.timeIntervalSince(previousTimestamp) > maxGap
            } else {
                isGap = false
            }

            let isBoundaryEvent = record.eventType == .sleep || record.eventType == .wake
            if isGap || isBoundaryEvent {
                if isGap {
                    gapCount += 1
                }
                segmentID += 1
                closeActiveSession()
            }

            let pointKey = "\(record.id ?? Int64(index))-\(record.timestampMilliseconds)"
            if let percentage = record.percentage {
                percentagePoints.append(
                    ChartPoint(
                        id: "pct-\(pointKey)",
                        timestamp: record.timestamp,
                        value: percentage,
                        segmentID: segmentID,
                        chargingState: record.chargingState
                    )
                )
            }

            if let watts = record.netPowerWatts {
                powerPoints.append(
                    ChartPoint(
                        id: "pwr-\(pointKey)",
                        timestamp: record.timestamp,
                        value: watts,
                        segmentID: segmentID,
                        chargingState: record.chargingState
                    )
                )
            }

            if let health = record.healthPercentage {
                healthPoints.append(
                    ChartPoint(
                        id: "hlth-\(pointKey)",
                        timestamp: record.timestamp,
                        value: health,
                        segmentID: segmentID,
                        chargingState: record.chargingState
                    )
                )
            }

            if let fullCap = record.fullChargeCapacityMAh {
                capacityPoints.append(
                    ChartPoint(
                        id: "cap-\(pointKey)",
                        timestamp: record.timestamp,
                        value: fullCap,
                        segmentID: segmentID,
                        chargingState: record.chargingState
                    )
                )
            }

            let recordKind: PowerSessionRecord.Kind?
            switch record.chargingState {
            case .charging:
                recordKind = .charging
            case .discharging:
                recordKind = .discharging
            case .charged, .notCharging, .unknown:
                recordKind = nil
            }

            if record.eventType != .sleep, let recordKind {
                if activeKind == recordKind {
                    activeEnd = record
                    activeSampleCount += 1
                    if let watts = record.netPowerWatts {
                        activePowerValues.append(watts)
                    }
                } else {
                    closeActiveSession()
                    activeKind = recordKind
                    activeStart = record
                    activeEnd = record
                    activeSampleCount = 1
                    activePowerValues.removeAll(keepingCapacity: true)
                    if let watts = record.netPowerWatts {
                        activePowerValues.append(watts)
                    }
                }
            } else {
                closeActiveSession()
            }

            previousTimestamp = record.timestamp
        }

        closeActiveSession()

        let chargingSessions = sessions.filter { $0.kind == .charging }
        let totalChargingDuration: TimeInterval? = chargingSessions.isEmpty
            ? nil
            : chargingSessions.reduce(0) { $0 + $1.duration }
        let averageChargingSessionDuration: TimeInterval? = chargingSessions.isEmpty
            ? nil
            : (chargingSessions.reduce(0) { $0 + $1.duration } / Double(chargingSessions.count))

        let dischargingWatts = sorted.compactMap { record -> Double? in
            guard record.chargingState == .discharging,
                  let watts = record.netPowerWatts,
                  watts < -0.05 else {
                return nil
            }
            return watts
        }
        let averageDischargeWatts: Double? = dischargingWatts.isEmpty
            ? nil
            : dischargingWatts.reduce(0, +) / Double(dischargingWatts.count)

        let dischargingSessionsWithDelta = sessions.filter { session in
            session.kind == .discharging
                && session.duration >= 60.0
                && session.startPercentage != nil
                && session.endPercentage != nil
                && (session.percentageDelta ?? 0) <= 0
        }
        let totalDischargeDrop = dischargingSessionsWithDelta.reduce(0.0) { partial, session in
            partial + Double(abs(session.percentageDelta ?? 0))
        }
        let totalDischargeHours = dischargingSessionsWithDelta.reduce(0.0) { partial, session in
            partial + (session.duration / 3_600.0)
        }
        let averageDischargePercentPerHour: Double? = totalDischargeHours > 0
            ? (totalDischargeDrop / totalDischargeHours)
            : nil

        let peakChargingWatts = sorted.compactMap { record -> Double? in
            guard let watts = record.netPowerWatts, watts > 0.05 else { return nil }
            return watts
        }.max()

        let peakDischargingWatts = sorted.compactMap { record -> Double? in
            guard let watts = record.netPowerWatts, watts < -0.05 else { return nil }
            return watts
        }.min()

        return BatteryAnalyticsSummary(
            range: range,
            recordCount: sorted.count,
            percentagePoints: percentagePoints,
            powerPoints: powerPoints,
            healthPoints: healthPoints,
            capacityPoints: capacityPoints,
            sessions: sessions.reversed(),
            totalChargingDuration: totalChargingDuration,
            averageChargingSessionDuration: averageChargingSessionDuration,
            averageDischargeWatts: averageDischargeWatts,
            averageDischargePercentPerHour: averageDischargePercentPerHour,
            peakChargingWatts: peakChargingWatts,
            peakDischargingWatts: peakDischargingWatts,
            gapCount: gapCount
        )
    }

    static func formatDuration(_ duration: TimeInterval?) -> String {
        guard let duration else { return "Unavailable" }
        let totalMinutes = Int((duration / 60.0).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        if minutes > 0 {
            return "\(minutes)m"
        }
        return "\(max(0, Int(duration.rounded())))s"
    }
}
