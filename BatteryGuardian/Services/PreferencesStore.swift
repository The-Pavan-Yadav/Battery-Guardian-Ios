import Foundation

protocol PreferencesStoring: AnyObject {
    func load() -> AppPreferences
    func save(_ preferences: AppPreferences)
}

final class UserDefaultsPreferencesStore: PreferencesStoring {
    private enum Keys {
        static let menuBarDisplayMode = "preferences.menuBarDisplayMode"
        static let temperatureUnit = "preferences.temperatureUnit"
        static let refreshInterval = "preferences.refreshInterval"
        static let historySamplingInterval = "preferences.historySamplingInterval"
        static let retentionPeriod = "preferences.retentionPeriod"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppPreferences {
        let menuBarDisplayMode = defaults.string(forKey: Keys.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:))
            ?? AppPreferences.default.menuBarDisplayMode

        let temperatureUnit = defaults.string(forKey: Keys.temperatureUnit)
            .flatMap(TemperatureUnit.init(rawValue:))
            ?? AppPreferences.default.temperatureUnit

        let refreshInterval = defaults.object(forKey: Keys.refreshInterval) != nil
            ? RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval)) ?? AppPreferences.default.refreshInterval
            : AppPreferences.default.refreshInterval

        let historySamplingInterval = defaults.object(forKey: Keys.historySamplingInterval) != nil
            ? HistorySamplingInterval(rawValue: defaults.integer(forKey: Keys.historySamplingInterval)) ?? AppPreferences.default.historySamplingInterval
            : AppPreferences.default.historySamplingInterval

        let retentionPeriod = defaults.object(forKey: Keys.retentionPeriod) != nil
            ? RetentionPeriod(rawValue: defaults.integer(forKey: Keys.retentionPeriod)) ?? AppPreferences.default.retentionPeriod
            : AppPreferences.default.retentionPeriod

        return AppPreferences(
            menuBarDisplayMode: menuBarDisplayMode,
            temperatureUnit: temperatureUnit,
            refreshInterval: refreshInterval,
            historySamplingInterval: historySamplingInterval,
            retentionPeriod: retentionPeriod
        )
    }

    func save(_ preferences: AppPreferences) {
        defaults.set(preferences.menuBarDisplayMode.rawValue, forKey: Keys.menuBarDisplayMode)
        defaults.set(preferences.temperatureUnit.rawValue, forKey: Keys.temperatureUnit)
        defaults.set(preferences.refreshInterval.rawValue, forKey: Keys.refreshInterval)
        defaults.set(preferences.historySamplingInterval.rawValue, forKey: Keys.historySamplingInterval)
        defaults.set(preferences.retentionPeriod.rawValue, forKey: Keys.retentionPeriod)
    }
}
