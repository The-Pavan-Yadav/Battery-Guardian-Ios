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

enum PowerFlowDirection: String, Equatable, Sendable {
    case intoBattery
    case fromBattery
    case idle
    case unavailable

    var title: String {
        switch self {
        case .intoBattery:
            return "Charging Battery"
        case .fromBattery:
            return "Discharging Battery"
        case .idle:
            return "Battery Idle"
        case .unavailable:
            return "Direction Unavailable"
        }
    }

    var routeDescription: String {
        switch self {
        case .intoBattery:
            return "Power Adapter → Battery"
        case .fromBattery:
            return "Battery → MacBook"
        case .idle:
            return "Power Adapter → MacBook"
        case .unavailable:
            return "No power flow reading"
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
    let degradationPercentage: Double?
    let adapterWatts: Int?
    let voltageMillivolts: Int?
    let amperageMilliamps: Int64?
    let designCapacityMAh: Int?
    let fullChargeCapacityMAh: Int?
    let cycleCount: Int?
    let batteryCondition: String?
    let temperatureCelsius: Double?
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
        degradationPercentage: Double? = nil,
        adapterWatts: Int? = nil,
        voltageMillivolts: Int? = nil,
        amperageMilliamps: Int64? = nil,
        designCapacityMAh: Int? = nil,
        fullChargeCapacityMAh: Int? = nil,
        cycleCount: Int? = nil,
        batteryCondition: String? = nil,
        temperatureCelsius: Double? = nil,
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
        self.degradationPercentage = degradationPercentage
        self.adapterWatts = adapterWatts
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.designCapacityMAh = designCapacityMAh
        self.fullChargeCapacityMAh = fullChargeCapacityMAh
        self.cycleCount = cycleCount
        self.batteryCondition = batteryCondition
        self.temperatureCelsius = temperatureCelsius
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
            return "Actual flow into battery"
        }
        if netPowerWatts < -0.05 {
            return "Actual flow from battery"
        }
        return "Balanced · idle"
    }

    var formattedAdapterWatts: String {
        guard let adapterWatts else {
            return "Unavailable"
        }
        return "\(adapterWatts) W"
    }

    var formattedVoltage: String {
        guard let voltageMillivolts else {
            return "Unavailable"
        }
        return String(format: "%.2f V", Double(voltageMillivolts) / 1000.0)
    }

    var formattedAmperage: String {
        guard let amperageMilliamps else {
            return "Unavailable"
        }
        if amperageMilliamps == 0 {
            return "0 mA"
        }
        let formatter = Self.integerFormatter
        let magnitude = formatter.string(from: NSNumber(value: abs(amperageMilliamps))) ?? "\(abs(amperageMilliamps))"
        let sign = amperageMilliamps > 0 ? "+" : "-"
        return "\(sign)\(magnitude) mA"
    }

    var formattedAmperageSubtitle: String {
        guard let amperageMilliamps else {
            return "Sensor unavailable"
        }
        if amperageMilliamps == 0 {
            return "0.00 A · no net current"
        }
        let amps = Double(amperageMilliamps) / 1000.0
        return String(format: "%+.2f A battery current", amps)
    }

    var powerFlowDirection: PowerFlowDirection {
        if let netPowerWatts {
            if netPowerWatts > 0.05 {
                return .intoBattery
            }
            if netPowerWatts < -0.05 {
                return .fromBattery
            }
            return .idle
        }

        switch chargingState {
        case .charging:
            return .intoBattery
        case .discharging:
            return .fromBattery
        case .charged, .notCharging:
            return .idle
        case .unknown:
            return .unavailable
        }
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

    var formattedDegradationPercentage: String {
        guard let degradationPercentage else {
            return "Unavailable"
        }
        return String(format: "%.1f%%", degradationPercentage)
    }

    var formattedDesignCapacity: String {
        guard let designCapacityMAh else {
            return "Unavailable"
        }
        let formatted = Self.integerFormatter.string(from: NSNumber(value: designCapacityMAh)) ?? "\(designCapacityMAh)"
        return "\(formatted) mAh"
    }

    var formattedFullChargeCapacity: String {
        guard let fullChargeCapacityMAh else {
            return "Unavailable"
        }
        let formatted = Self.integerFormatter.string(from: NSNumber(value: fullChargeCapacityMAh)) ?? "\(fullChargeCapacityMAh)"
        return "\(formatted) mAh"
    }

    var hasComparableCapacities: Bool {
        guard let design = designCapacityMAh, let full = fullChargeCapacityMAh else {
            return false
        }
        return Self.areComparableCapacities(designMAh: design, fullChargeMAh: full)
    }

    static func areComparableCapacities(designMAh: Int, fullChargeMAh: Int) -> Bool {
        designMAh >= 500 && fullChargeMAh >= 100
    }

    var capacityLossMAh: Int? {
        guard hasComparableCapacities,
              let design = designCapacityMAh,
              let full = fullChargeCapacityMAh else {
            return nil
        }
        return max(0, design - full)
    }

    var formattedCapacityLoss: String {
        guard let capacityLossMAh else {
            return "Unavailable"
        }
        let formatted = Self.integerFormatter.string(from: NSNumber(value: capacityLossMAh)) ?? "\(capacityLossMAh)"
        return "\(formatted) mAh"
    }

    var formattedCycleCount: String {
        guard let cycleCount else {
            return "Unavailable"
        }
        return Self.integerFormatter.string(from: NSNumber(value: cycleCount)) ?? "\(cycleCount)"
    }

    var formattedCondition: String {
        guard let batteryCondition, !batteryCondition.isEmpty else {
            return "Unavailable"
        }
        return batteryCondition
    }

    var formattedTemperature: String {
        guard let temperatureCelsius else {
            return "Unavailable"
        }
        return String(format: "%.1f °C", temperatureCelsius)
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

    private static let integerFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.groupingSeparator = ","
        return formatter
    }()

    private static func formatDuration(minutes: Int) -> String {
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours > 0 {
            return "\(hours)h \(remainingMinutes)m"
        }
        return "\(remainingMinutes)m"
    }
}
