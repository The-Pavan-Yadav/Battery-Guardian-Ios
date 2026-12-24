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
}
