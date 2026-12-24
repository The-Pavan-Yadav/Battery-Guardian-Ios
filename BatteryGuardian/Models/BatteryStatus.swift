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
            return "Status Unavailable"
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
            return "Unknown"
        }
    }
}

struct BatteryStatus: Equatable, Sendable {
    let percentage: Int?
    let chargingState: ChargingState
    let powerSource: PowerSourceType
    let isBatteryPresent: Bool
    let lastUpdated: Date

    var formattedPercentage: String {
        guard let percentage else {
            return "--"
        }
        return "\(percentage)%"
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
}
