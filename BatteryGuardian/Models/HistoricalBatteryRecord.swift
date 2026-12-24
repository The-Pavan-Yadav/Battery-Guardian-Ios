import Foundation

enum BatteryRecordEventType: String, Equatable, Sendable {
    case sample
    case powerStateChange
    case sleep
    case wake
}

enum AnalyticsTimeRange: String, CaseIterable, Identifiable, Sendable {
    case oneHour = "1H"
    case twentyFourHours = "24H"
    case sevenDays = "7D"
    case thirtyDays = "30D"

    var id: String { rawValue }

    var duration: TimeInterval {
        switch self {
        case .oneHour:
            return 3_600
        case .twentyFourHours:
            return 86_400
        case .sevenDays:
            return 7 * 86_400
        case .thirtyDays:
            return 30 * 86_400
        }
    }

    var title: String { rawValue }

    var description: String {
        switch self {
        case .oneHour:
            return "Last 1 hour"
        case .twentyFourHours:
            return "Last 24 hours"
        case .sevenDays:
            return "Last 7 days"
        case .thirtyDays:
            return "Last 30 days"
        }
    }

    func startDate(relativeTo now: Date = .now) -> Date {
        now.addingTimeInterval(-duration)
    }
}

struct HistoricalBatteryRecord: Identifiable, Equatable, Sendable {
    let id: Int64?
    let timestamp: Date
    let eventType: BatteryRecordEventType
    let percentage: Int?
    let chargingState: ChargingState
    let powerSource: PowerSourceType
    let isChargerConnected: Bool?
    let netPowerWatts: Double?
    let voltageMillivolts: Int?
    let amperageMilliamps: Int64?
    let healthPercentage: Int?
    let degradationPercentage: Double?
    let designCapacityMAh: Int?
    let fullChargeCapacityMAh: Int?
    let cycleCount: Int?
    let temperatureCelsius: Double?
    let batteryCondition: String?

    init(
        id: Int64? = nil,
        timestamp: Date,
        eventType: BatteryRecordEventType,
        percentage: Int?,
        chargingState: ChargingState,
        powerSource: PowerSourceType,
        isChargerConnected: Bool? = nil,
        netPowerWatts: Double? = nil,
        voltageMillivolts: Int? = nil,
        amperageMilliamps: Int64? = nil,
        healthPercentage: Int? = nil,
        degradationPercentage: Double? = nil,
        designCapacityMAh: Int? = nil,
        fullChargeCapacityMAh: Int? = nil,
        cycleCount: Int? = nil,
        temperatureCelsius: Double? = nil,
        batteryCondition: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.eventType = eventType
        self.percentage = percentage
        self.chargingState = chargingState
        self.powerSource = powerSource
        self.isChargerConnected = isChargerConnected
        self.netPowerWatts = netPowerWatts
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.healthPercentage = healthPercentage
        self.degradationPercentage = degradationPercentage
        self.designCapacityMAh = designCapacityMAh
        self.fullChargeCapacityMAh = fullChargeCapacityMAh
        self.cycleCount = cycleCount
        self.temperatureCelsius = temperatureCelsius
        self.batteryCondition = batteryCondition
    }

    init(status: BatteryStatus, eventType: BatteryRecordEventType) {
        self.init(
            id: nil,
            timestamp: status.lastUpdated,
            eventType: eventType,
            percentage: status.percentage,
            chargingState: status.chargingState,
            powerSource: status.powerSource,
            isChargerConnected: status.isChargerConnected,
            netPowerWatts: status.netPowerWatts,
            voltageMillivolts: status.voltageMillivolts,
            amperageMilliamps: status.amperageMilliamps,
            healthPercentage: status.healthPercentage,
            degradationPercentage: status.degradationPercentage,
            designCapacityMAh: status.designCapacityMAh,
            fullChargeCapacityMAh: status.fullChargeCapacityMAh,
            cycleCount: status.cycleCount,
            temperatureCelsius: status.temperatureCelsius,
            batteryCondition: status.batteryCondition
        )
    }

    var timestampMilliseconds: Int64 {
        Int64((timestamp.timeIntervalSince1970 * 1000.0).rounded())
    }
}

struct ChartPoint<Value: Equatable & Sendable>: Identifiable, Equatable, Sendable {
    let id: String
    let timestamp: Date
    let value: Value
    let segmentID: Int
    let chargingState: ChargingState
}

struct PowerSessionRecord: Identifiable, Equatable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case charging
        case discharging

        var title: String {
            switch self {
            case .charging:
                return "Charging"
            case .discharging:
                return "Discharging"
            }
        }
    }

    let id: String
    let kind: Kind
    let startDate: Date
    let endDate: Date
    let startPercentage: Int?
    let endPercentage: Int?
    let averagePowerWatts: Double?
    let sampleCount: Int

    var duration: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }

    var percentageDelta: Int? {
        guard let startPercentage, let endPercentage else { return nil }
        return endPercentage - startPercentage
    }

    var formattedDuration: String {
        let totalMinutes = Int((duration / 60.0).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        if minutes > 0 {
            return "\(minutes)m"
        }
        let seconds = max(0, Int(duration.rounded()))
        return "\(seconds)s"
    }
}

struct BatteryAnalyticsSummary: Equatable, Sendable {
    let range: AnalyticsTimeRange
    let recordCount: Int
    let percentagePoints: [ChartPoint<Int>]
    let powerPoints: [ChartPoint<Double>]
    let healthPoints: [ChartPoint<Int>]
    let capacityPoints: [ChartPoint<Int>]
    let sessions: [PowerSessionRecord]
    let totalChargingDuration: TimeInterval?
    let averageChargingSessionDuration: TimeInterval?
    let averageDischargeWatts: Double?
    let averageDischargePercentPerHour: Double?
    let peakChargingWatts: Double?
    let peakDischargingWatts: Double?
    let gapCount: Int
}
