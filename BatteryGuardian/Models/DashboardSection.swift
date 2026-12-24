import Foundation

enum DashboardSection: String, CaseIterable, Identifiable, Sendable {
    case overview
    case batteryHealth
    case analytics
    case charging
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview:
            return "Overview"
        case .batteryHealth:
            return "Battery Health"
        case .analytics:
            return "Analytics"
        case .charging:
            return "Charging"
        case .settings:
            return "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .overview:
            return "square.grid.2x2"
        case .batteryHealth:
            return "heart.text.square"
        case .analytics:
            return "chart.xyaxis.line"
        case .charging:
            return "bolt.circle"
        case .settings:
            return "gearshape"
        }
    }

    var isImplemented: Bool {
        switch self {
        case .overview, .batteryHealth, .charging:
            return true
        case .analytics, .settings:
            return false
        }
    }

    var phaseDescription: String {
        switch self {
        case .overview:
            return "Live battery status, power flow, and real-time session trends."
        case .batteryHealth:
            return "Design capacity, full charge capacity, cycle count, degradation, condition, and temperature."
        case .analytics:
            return "Historical battery percentage, charge/discharge graphs, and local persistent storage will be added in a subsequent phase."
        case .charging:
            return "Real-time charging status, adapter wattage, net battery power, voltage, amperage, and live power flow."
        case .settings:
            return "Offline display preferences and sampling controls will be added in a subsequent phase."
        }
    }

    var plannedItems: [String] {
        switch self {
        case .overview, .batteryHealth, .charging:
            return []
        case .analytics:
            return [
                "Battery percentage history",
                "Charging and discharging graphs",
                "Historical power consumption",
                "Local persistent storage"
            ]
        case .settings:
            return [
                "Completely offline operation",
                "No notifications or alerts",
                "No cloud services or ads"
            ]
        }
    }
}
