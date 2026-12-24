import Foundation

enum ChargingState: String, Equatable, Sendable {
    case charging
    case discharging
    case charged
    case notCharging
    case unknown

    var displayText: String {
        switch self {
        case .charging:
            return "Charging"
        case .discharging:
            return "On Battery"
        case .charged:
            return "Fully Charged"
        case .notCharging:
            return "Plugged In · Not Charging"
        case .unknown:
            return "Unavailable"
        }
    }

    var isPluggedIn: Bool {
        switch self {
        case .charging, .charged, .notCharging:
            return true
        case .discharging, .unknown:
            return false
        }
    }
}

enum PowerSourceType: String, Equatable, Sendable {
    case battery
    case acPower
    case unknown

    var displayText: String {
        switch self {
        case .battery:
            return "Battery Power"
        case .acPower:
            return "Power Adapter"
        case .unknown:
            return "Unavailable"
        }
    }
}

struct BatterySample: Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let percentage: Int?
    let netPowerWatts: Double?
    let chargingState: ChargingState

    init(
        id: UUID = UUID(),
        timestamp: Date,
        percentage: Int?,
        netPowerWatts: Double?,
        chargingState: ChargingState
    ) {
        self.id = id
        self.timestamp = timestamp
        self.percentage = percentage
        self.netPowerWatts = netPowerWatts
        self.chargingState = chargingState
    }
}

struct BatteryStatus: Equatable, Sendable {
    let percentage: Int?
    let chargingState: ChargingState
    let powerSource: PowerSourceType
    let isBatteryPresent: Bool
    let isChargerConnected: Bool?
    let netPowerWatts: Double?
    let timeToEmptyMinutes: Int?
    let timeToFullMinutes: Int?
    let healthPercentage: Int?
    let adapterWatts: Int?
    let voltageMillivolts: Int?
    let amperageMilliamps: Int64?
    let designCapacityMAh: Int?
    let fullChargeCapacityMAh: Int?
    let cycleCount: Int?
    let lastUpdated: Date

    init(
        percentage: Int?,
        chargingState: ChargingState,
        powerSource: PowerSourceType,
        isBatteryPresent: Bool,
        isChargerConnected: Bool? = nil,
        netPowerWatts: Double? = nil,
        timeToEmptyMinutes: Int? = nil,
        timeToFullMinutes: Int? = nil,
        healthPercentage: Int? = nil,
        adapterWatts: Int? = nil,
        voltageMillivolts: Int? = nil,
        amperageMilliamps: Int64? = nil,
        designCapacityMAh: Int? = nil,
        fullChargeCapacityMAh: Int? = nil,
        cycleCount: Int? = nil,
        lastUpdated: Date
    ) {
        self.percentage = percentage
        self.chargingState = chargingState
        self.powerSource = powerSource
        self.isBatteryPresent = isBatteryPresent
        self.isChargerConnected = isChargerConnected
        self.netPowerWatts = netPowerWatts
        self.timeToEmptyMinutes = timeToEmptyMinutes
        self.timeToFullMinutes = timeToFullMinutes
        self.healthPercentage = healthPercentage
        self.adapterWatts = adapterWatts
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.designCapacityMAh = designCapacityMAh
        self.fullChargeCapacityMAh = fullChargeCapacityMAh
        self.cycleCount = cycleCount
        self.lastUpdated = lastUpdated
    }

    var formattedPercentage: String {
        guard let percentage else {
            return "--"
        }
        return "\(percentage)%"
    }

    var formattedNetPower: String {
        guard let netPowerWatts else {
            return "Unavailable"
        }
        if abs(netPowerWatts) < 0.05 {
            return "0.0 W"
        }
        return String(format: "%+.1f W", netPowerWatts)
    }

    var netPowerSubtitle: String {
        guard let netPowerWatts else {
            return "Sensor unavailable"
        }
        if netPowerWatts > 0.05 {
            return "Net charging input"
        }
        if netPowerWatts < -0.05 {
            return "Net discharge draw"
        }
        return "Balanced · idle"
    }

    var formattedTimeToEmpty: String {
        guard let timeToEmptyMinutes else {
            return "Unavailable"
        }
        return Self.formatDuration(minutes: timeToEmptyMinutes)
    }

    var formattedTimeToFull: String {
        guard let timeToFullMinutes else {
            return "Unavailable"
        }
        return Self.formatDuration(minutes: timeToFullMinutes)
    }

    var formattedHealthPercentage: String {
        guard let healthPercentage else {
            return "Unavailable"
        }
        return "\(healthPercentage)%"
    }

    var chargerStatusText: String {
        guard let isChargerConnected else {
            return "Unavailable"
        }
        return isChargerConnected ? "Connected" : "Not Connected"
    }

    var chargerSubtitle: String {
        guard let isChargerConnected else {
            return "Adapter state unknown"
        }
        if isChargerConnected {
            if let adapterWatts {
                return "\(adapterWatts) W power adapter"
            }
            return "Power adapter detected"
        }
        return "Running on internal battery"
    }

    var symbolName: String {
        guard isBatteryPresent else {
            return powerSource == .acPower ? "powerplug.fill" : "battery.0percent"
        }

        if chargingState == .charging {
            return "battery.100percent.bolt"
        }

        guard let percentage else {
            return "battery.0percent"
        }

        switch percentage {
        case 88...100:
            return "battery.100percent"
        case 63..<88:
            return "battery.75percent"
        case 38..<63:
            return "battery.50percent"
        case 13..<38:
            return "battery.25percent"
        default:
            return "battery.0percent"
        }
    }

    private static func formatDuration(minutes: Int) -> String {
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours > 0 {
            return "\(hours)h \(remainingMinutes)m"
        }
        return "\(remainingMinutes)m"
    }
}
