import Foundation

enum BatteryAnalyticsCalculator {
    static let defaultMaxChartPoints = 360

    /// Returns the maximum allowed gap between consecutive samples for a given sampling interval.
    /// Compatible with all supported intervals (1m, 5m, 15m, 30m) while tolerating timer coalescing.
    static func maxContinuousGap(for expectedSamplingInterval: TimeInterval) -> TimeInterval {
        let safeInterval = (expectedSamplingInterval.isFinite && expectedSamplingInterval > 0)
            ? expectedSamplingInterval
            : 300.0
        return max(safeInterval * 2.5, 180.0)
    }

    /// Computes analytics strictly from real historical records.
    /// Splits line segments and sessions across sleep/wake boundaries and missing-data gaps
    /// so charts and metrics never invent or interpolate across missing intervals.
    /// Chart point series are segment-preservingly decimated only when exceeding `maxChartPoints`
    /// while KPI summaries and sessions always use the full undecimated record set.
    static func summarize(
        records: [HistoricalBatteryRecord],
        range: AnalyticsTimeRange,
        expectedSamplingInterval: TimeInterval,
        maxChartPoints: Int = defaultMaxChartPoints
    ) -> BatteryAnalyticsSummary {
        let sorted = records.sorted {
            if $0.timestamp != $1.timestamp {
                return $0.timestamp < $1.timestamp
            }
            return ($0.id ?? 0) < ($1.id ?? 0)
        }

        let maxGap = maxContinuousGap(for: expectedSamplingInterval)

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
            percentagePoints: downsample(percentagePoints, maxPoints: maxChartPoints),
            powerPoints: downsample(powerPoints, maxPoints: maxChartPoints),
            healthPoints: downsample(healthPoints, maxPoints: maxChartPoints),
            capacityPoints: downsample(capacityPoints, maxPoints: maxChartPoints),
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

    /// Segment-preserving min/max decimation for real chart points.
    /// Never averages or invents synthetic readings; always preserves segment endpoints
    /// and local min/max extrema within each bucket.
    static func downsample<V: Comparable & Equatable & Sendable>(
        _ points: [ChartPoint<V>],
        maxPoints: Int
    ) -> [ChartPoint<V>] {
        guard maxPoints >= 4, points.count > maxPoints else {
            return points
        }

        // Partition by continuous segmentID preserving chronological order.
        var segments: [[ChartPoint<V>]] = []
        var current: [ChartPoint<V>] = []
        for point in points {
            if let last = current.last, last.segmentID != point.segmentID {
                segments.append(current)
                current = [point]
            } else {
                current.append(point)
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }

        let total = points.count
        var output: [ChartPoint<V>] = []
        output.reserveCapacity(maxPoints)

        for segment in segments {
            let share = max(2, Int((Double(segment.count) / Double(total) * Double(maxPoints)).rounded()))
            if segment.count <= share {
                output.append(contentsOf: segment)
                continue
            }

            let bucketCount = max(1, share / 2)
            var keptIndices: [Int] = [0]
            keptIndices.reserveCapacity(share + 2)

            for bucket in 0..<bucketCount {
                let start = (bucket * segment.count) / bucketCount
                let end = min(((bucket + 1) * segment.count) / bucketCount, segment.count)
                guard start < end else { continue }

                var minIdx = start
                var maxIdx = start
                for i in (start + 1)..<end {
                    if segment[i].value < segment[minIdx].value { minIdx = i }
                    if segment[i].value > segment[maxIdx].value { maxIdx = i }
                }

                let ordered = minIdx <= maxIdx ? [minIdx, maxIdx] : [maxIdx, minIdx]
                for idx in ordered where idx != keptIndices.last {
                    keptIndices.append(idx)
                }
            }

            let lastIdx = segment.count - 1
            if keptIndices.last != lastIdx {
                keptIndices.append(lastIdx)
            }

            for idx in keptIndices {
                output.append(segment[idx])
            }
        }

        return output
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
