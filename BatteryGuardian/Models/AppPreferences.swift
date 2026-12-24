import Foundation

enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case iconAndPercentage
    case iconOnly
    case percentageOnly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .iconAndPercentage:
            return "Icon and Percentage"
        case .iconOnly:
            return "Icon Only"
        case .percentageOnly:
            return "Percentage Only"
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Identifiable, Sendable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .celsius:
            return "°C"
        case .fahrenheit:
            return "°F"
        }
    }

    var displayName: String {
        switch self {
        case .celsius:
            return "Celsius (°C)"
        case .fahrenheit:
            return "Fahrenheit (°F)"
        }
    }

    func convert(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius:
            return celsius
        case .fahrenheit:
            return (celsius * 9.0 / 5.0) + 32.0
        }
    }

    func format(celsius: Double?) -> String {
        guard let celsius else {
            return "Unavailable"
        }
        return String(format: "%.1f %@", convert(fromCelsius: celsius), symbol)
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30
    case sixtySeconds = 60

    var id: Int { rawValue }

    var seconds: TimeInterval { TimeInterval(rawValue) }

    var displayName: String {
        switch self {
        case .fiveSeconds:
            return "5 seconds"
        case .tenSeconds:
            return "10 seconds"
        case .thirtySeconds:
            return "30 seconds"
        case .sixtySeconds:
            return "60 seconds"
        }
    }
}

enum HistorySamplingInterval: Int, CaseIterable, Identifiable, Sendable {
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case thirtyMinutes = 1_800

    var id: Int { rawValue }

    var seconds: TimeInterval { TimeInterval(rawValue) }

    var displayName: String {
        switch self {
        case .oneMinute:
            return "Every 1 minute"
        case .fiveMinutes:
            return "Every 5 minutes"
        case .fifteenMinutes:
            return "Every 15 minutes"
        case .thirtyMinutes:
            return "Every 30 minutes"
        }
    }
}

enum RetentionPeriod: Int, CaseIterable, Identifiable, Sendable {
    case sevenDays = 7
    case thirtyDays = 30
    case ninetyDays = 90
    case oneYear = 365

    var id: Int { rawValue }

    var seconds: TimeInterval {
        TimeInterval(rawValue) * 86_400.0
    }

    var displayName: String {
        switch self {
        case .sevenDays:
            return "7 days"
        case .thirtyDays:
            return "30 days"
        case .ninetyDays:
            return "90 days"
        case .oneYear:
            return "1 year"
        }
    }

    func cutoffDate(relativeTo now: Date = .now) -> Date {
        now.addingTimeInterval(-seconds)
    }
}

struct AppPreferences: Equatable, Sendable {
    var menuBarDisplayMode: MenuBarDisplayMode
    var temperatureUnit: TemperatureUnit
    var refreshInterval: RefreshInterval
    var historySamplingInterval: HistorySamplingInterval
    var retentionPeriod: RetentionPeriod

    nonisolated static let `default` = AppPreferences(
        menuBarDisplayMode: .iconAndPercentage,
        temperatureUnit: .celsius,
        refreshInterval: .tenSeconds,
        historySamplingInterval: .fiveMinutes,
        retentionPeriod: .thirtyDays
    )
}
