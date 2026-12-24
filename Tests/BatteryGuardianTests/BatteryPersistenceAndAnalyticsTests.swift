import Foundation
import XCTest
@testable import BatteryGuardian

private final class InMemoryPreferencesStore: PreferencesStoring {
    var stored: AppPreferences = .default
    private(set) var saveCount = 0

    func load() -> AppPreferences {
        stored
    }

    func save(_ preferences: AppPreferences) {
        stored = preferences
        saveCount += 1
    }
}

private final class MockLoginItemService: LoginItemManaging {
    var status: LoginItemStatus = .disabled
    var errorToThrow: Error?

    func setEnabled(_ enabled: Bool) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        status = enabled ? .enabled : .disabled
    }
}

private final class MockLifecycleObserver: SystemPowerLifecycleObserving {
    private var onWillSleep: (@Sendable () -> Void)?
    private var onDidWake: (@Sendable () -> Void)?

    func startObserving(
        onWillSleep: @escaping @Sendable () -> Void,
        onDidWake: @escaping @Sendable () -> Void
    ) {
        self.onWillSleep = onWillSleep
        self.onDidWake = onDidWake
    }

    func stopObserving() {
        onWillSleep = nil
        onDidWake = nil
    }

    func simulateSleep() {
        onWillSleep?()
    }

    func simulateWake() {
        onDidWake?()
    }
}

private final class StubBatteryService: BatteryMonitoring {
    var result: Result<BatteryStatus, BatteryServiceError>
    private var onChange: (@Sendable () -> Void)?

    init(result: Result<BatteryStatus, BatteryServiceError>) {
        self.result = result
    }

    func readBatteryStatus() -> Result<BatteryStatus, BatteryServiceError> {
        result
    }

    func startMonitoring(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    func stopMonitoring() {
        onChange = nil
    }

    func emitChange() {
        onChange?()
    }
}

final class BatteryPersistenceAndAnalyticsTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDown() {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        super.tearDown()
    }

    private func makeTempDBURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BatteryGuardianTests-\(UUID().uuidString)", isDirectory: true)
        tempURLs.append(dir)
        return dir.appendingPathComponent("history.sqlite3")
    }

    // MARK: - SQLite Persistence

    func testSQLitePersistsRecordsAcrossReopen() throws {
        let url = makeTempDBURL()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        do {
            let store = try SQLiteBatteryHistoryStore(fileURL: url)
            let record = HistoricalBatteryRecord(
                timestamp: t0,
                eventType: .sample,
                percentage: 78,
                chargingState: .charging,
                powerSource: .acPower,
                isChargerConnected: true,
                netPowerWatts: 22.4,
                voltageMillivolts: 12_100,
                amperageMilliamps: 1_850,
                healthPercentage: 92,
                degradationPercentage: 8.0,
                designCapacityMAh: 5_000,
                fullChargeCapacityMAh: 4_600,
                cycleCount: 140,
                temperatureCelsius: 30.2,
                batteryCondition: "Normal"
            )
            XCTAssertEqual(try store.insert(record).get(), true)
            XCTAssertNotNil(store.databaseSizeBytes())
            XCTAssertGreaterThan(store.databaseSizeBytes() ?? 0, 0)
        }

        // Reopen on the same file URL
        let reopened = try SQLiteBatteryHistoryStore(fileURL: url)
        let fetched = try reopened.fetchRecords(from: nil, to: nil).get()
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched[0].percentage, 78)
        XCTAssertEqual(fetched[0].chargingState, .charging)
        XCTAssertEqual(fetched[0].netPowerWatts ?? 0, 22.4, accuracy: 0.001)
        XCTAssertEqual(fetched[0].voltageMillivolts, 12_100)
        XCTAssertEqual(fetched[0].amperageMilliamps, 1_850)
        XCTAssertEqual(fetched[0].healthPercentage, 92)
        XCTAssertEqual(fetched[0].temperatureCelsius ?? 0, 30.2, accuracy: 0.01)
        XCTAssertEqual(fetched[0].batteryCondition, "Normal")
    }

    func testSQLitePreventsDuplicateRecords() throws {
        let store = try SQLiteBatteryHistoryStore(fileURL: nil)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let first = HistoricalBatteryRecord(
            timestamp: t0,
            eventType: .sample,
            percentage: 60,
            chargingState: .discharging,
            powerSource: .battery,
            netPowerWatts: -10.0
        )
        let duplicateSameTimestamp = HistoricalBatteryRecord(
            timestamp: t0,
            eventType: .sample,
            percentage: 60,
            chargingState: .discharging,
            powerSource: .battery,
            netPowerWatts: -10.0
        )
        let rapidDuplicate = HistoricalBatteryRecord(
            timestamp: t0.addingTimeInterval(0.4),
            eventType: .sample,
            percentage: 60,
            chargingState: .discharging,
            powerSource: .battery,
            netPowerWatts: -10.02
        )
        let changedState = HistoricalBatteryRecord(
            timestamp: t0.addingTimeInterval(0.5),
            eventType: .powerStateChange,
            percentage: 60,
            chargingState: .charging,
            powerSource: .acPower,
            netPowerWatts: 20.0
        )
        let duplicatePowerStateChange = HistoricalBatteryRecord(
            timestamp: t0.addingTimeInterval(5.0),
            eventType: .powerStateChange,
            percentage: 60,
            chargingState: .charging,
            powerSource: .acPower,
            netPowerWatts: 20.01
        )

        XCTAssertEqual(try store.insert(first).get(), true)
        XCTAssertEqual(try store.insert(duplicateSameTimestamp).get(), false)
        XCTAssertEqual(try store.insert(rapidDuplicate).get(), false)
        XCTAssertEqual(try store.insert(changedState).get(), true)
        XCTAssertEqual(try store.insert(duplicatePowerStateChange).get(), false)
        XCTAssertEqual(try store.recordCount().get(), 2)
        XCTAssertNil(store.databaseSizeBytes()) // in-memory DB has no file size
    }

    func testSQLiteDateRangeFilteringRetentionAndClear() throws {
        let store = try SQLiteBatteryHistoryStore(fileURL: nil)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let oldRecord = HistoricalBatteryRecord(
            timestamp: now.addingTimeInterval(-10 * 86_400),
            eventType: .sample,
            percentage: 40,
            chargingState: .discharging,
            powerSource: .battery
        )
        let recentRecord = HistoricalBatteryRecord(
            timestamp: now.addingTimeInterval(-3_600),
            eventType: .sample,
            percentage: 75,
            chargingState: .charging,
            powerSource: .acPower
        )

        _ = try store.insert(oldRecord).get()
        _ = try store.insert(recentRecord).get()

        let last24h = try store.fetchRecords(from: AnalyticsTimeRange.twentyFourHours.startDate(relativeTo: now), to: now).get()
        XCTAssertEqual(last24h.count, 1)
        XCTAssertEqual(last24h[0].percentage, 75)

        let pruned = try store.pruneRecords(olderThan: RetentionPeriod.sevenDays.cutoffDate(relativeTo: now)).get()
        XCTAssertEqual(pruned, 1)
        XCTAssertEqual(try store.recordCount().get(), 1)

        try store.clearAllRecords().get()
        XCTAssertEqual(try store.recordCount().get(), 0)
        XCTAssertNil(try store.latestRecord().get())
    }

    // MARK: - Analytics Calculations

    func testAnalyticsEmptyInputProducesNoFabricatedData() {
        let summary = BatteryAnalyticsCalculator.summarize(
            records: [],
            range: .twentyFourHours,
            expectedSamplingInterval: 300
        )

        XCTAssertEqual(summary.recordCount, 0)
        XCTAssertTrue(summary.percentagePoints.isEmpty)
        XCTAssertTrue(summary.powerPoints.isEmpty)
        XCTAssertTrue(summary.healthPoints.isEmpty)
        XCTAssertTrue(summary.sessions.isEmpty)
        XCTAssertNil(summary.totalChargingDuration)
        XCTAssertNil(summary.averageChargingSessionDuration)
        XCTAssertNil(summary.averageDischargeWatts)
        XCTAssertNil(summary.averageDischargePercentPerHour)
        XCTAssertNil(summary.peakChargingWatts)
        XCTAssertNil(summary.peakDischargingWatts)
        XCTAssertEqual(summary.gapCount, 0)
    }

    func testAnalyticsSplitsSegmentsOnGapAndSleepWakeAndCalculatesMetrics() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let records: [HistoricalBatteryRecord] = [
            // Charging session 1 (20 min, 50% -> 65%)
            HistoricalBatteryRecord(
                timestamp: t0,
                eventType: .sample,
                percentage: 50,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 20.0,
                healthPercentage: 92,
                fullChargeCapacityMAh: 4_600
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(600),
                eventType: .sample,
                percentage: 58,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 28.5,
                healthPercentage: 92,
                fullChargeCapacityMAh: 4_600
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(1_200),
                eventType: .sample,
                percentage: 65,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 18.0,
                healthPercentage: 92,
                fullChargeCapacityMAh: 4_600
            ),
            // Large gap (2 hours > 900s max gap) + wake event
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(8_400),
                eventType: .wake,
                percentage: 64,
                chargingState: .discharging,
                powerSource: .battery,
                netPowerWatts: -10.0,
                healthPercentage: 91,
                fullChargeCapacityMAh: 4_550
            ),
            // Discharging session (30 min, 64% -> 58%, i.e. 12%/hr) with 10-min intervals
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(9_000),
                eventType: .sample,
                percentage: 62,
                chargingState: .discharging,
                powerSource: .battery,
                netPowerWatts: -16.0,
                healthPercentage: 91,
                fullChargeCapacityMAh: 4_550
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(9_600),
                eventType: .sample,
                percentage: 60,
                chargingState: .discharging,
                powerSource: .battery,
                netPowerWatts: -12.0,
                healthPercentage: 91,
                fullChargeCapacityMAh: 4_550
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(10_200),
                eventType: .sample,
                percentage: 58,
                chargingState: .discharging,
                powerSource: .battery,
                netPowerWatts: -10.0,
                healthPercentage: 91,
                fullChargeCapacityMAh: 4_550
            )
        ]

        let summary = BatteryAnalyticsCalculator.summarize(
            records: records,
            range: .twentyFourHours,
            expectedSamplingInterval: 300
        )

        XCTAssertEqual(summary.recordCount, 7)
        XCTAssertEqual(summary.gapCount, 1)

        // Ensure percentage segments are separated across the gap/wake boundary
        let distinctSegments = Set(summary.percentagePoints.map(\.segmentID))
        XCTAssertEqual(distinctSegments.count, 2)

        XCTAssertEqual(summary.sessions.count, 2)
        XCTAssertEqual(summary.totalChargingDuration ?? 0, 1_200, accuracy: 0.1)
        XCTAssertEqual(summary.averageChargingSessionDuration ?? 0, 1_200, accuracy: 0.1)
        XCTAssertEqual(summary.peakChargingWatts ?? 0, 28.5, accuracy: 0.001)
        XCTAssertEqual(summary.peakDischargingWatts ?? 0, -16.0, accuracy: 0.001)
        XCTAssertEqual(summary.averageDischargeWatts ?? 0, -12.0, accuracy: 0.001)
        // 6% drop over 0.5h = 12%/h
        XCTAssertEqual(summary.averageDischargePercentPerHour ?? 0, 12.0, accuracy: 0.01)
        XCTAssertEqual(summary.healthPoints.count, 7)
        XCTAssertEqual(summary.capacityPoints.count, 7)
    }

    func testAnalyticsDoesNotCreateSessionFromSinglePointOrAcrossSleep() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let records: [HistoricalBatteryRecord] = [
            HistoricalBatteryRecord(
                timestamp: t0,
                eventType: .sample,
                percentage: 80,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 20.0
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(60),
                eventType: .sleep,
                percentage: 81,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 18.0
            ),
            HistoricalBatteryRecord(
                timestamp: t0.addingTimeInterval(120),
                eventType: .wake,
                percentage: 81,
                chargingState: .charging,
                powerSource: .acPower,
                netPowerWatts: 15.0
            )
        ]

        let summary = BatteryAnalyticsCalculator.summarize(
            records: records,
            range: .oneHour,
            expectedSamplingInterval: 300
        )

        XCTAssertTrue(summary.sessions.isEmpty)
        XCTAssertNil(summary.totalChargingDuration)
    }

    // MARK: - CSV Export

    func testCSVExporterFormatsUnitsAndEscapesSpecialCharacters() {
        let record = HistoricalBatteryRecord(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            eventType: .sample,
            percentage: 85,
            chargingState: .charging,
            powerSource: .acPower,
            isChargerConnected: true,
            netPowerWatts: 21.5,
            voltageMillivolts: 12_000,
            amperageMilliamps: 1_792,
            healthPercentage: 94,
            degradationPercentage: 6.0,
            designCapacityMAh: 5_000,
            fullChargeCapacityMAh: 4_700,
            cycleCount: 95,
            temperatureCelsius: 30.0,
            batteryCondition: "Normal, \"Good\""
        )

        let csvC = BatteryCSVExporter.export(records: [record], temperatureUnit: .celsius)
        XCTAssertTrue(csvC.contains("temperature_c"))
        XCTAssertTrue(csvC.contains("30.00"))
        XCTAssertTrue(csvC.contains("\"Normal, \"\"Good\"\"\""))

        let csvF = BatteryCSVExporter.export(records: [record], temperatureUnit: .fahrenheit)
        XCTAssertTrue(csvF.contains("temperature_f"))
        XCTAssertTrue(csvF.contains("86.00"))
    }

    // MARK: - Preferences & Temperature

    func testUserDefaultsPreferencesStoreRoundTripsAndDefaults() {
        let suiteName = "BatteryGuardianPrefsTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsPreferencesStore(defaults: defaults)
        XCTAssertEqual(store.load(), .default)

        let custom = AppPreferences(
            menuBarDisplayMode: .percentageOnly,
            temperatureUnit: .fahrenheit,
            refreshInterval: .thirtySeconds,
            historySamplingInterval: .fifteenMinutes,
            retentionPeriod: .ninetyDays
        )
        store.save(custom)
        XCTAssertEqual(store.load(), custom)
    }

    func testTemperatureUnitConversionAndFormatting() {
        XCTAssertEqual(TemperatureUnit.celsius.format(celsius: 31.4), "31.4 °C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.convert(fromCelsius: 0), 32.0, accuracy: 0.001)
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(celsius: 30.0), "86.0 °F")
        XCTAssertEqual(TemperatureUnit.celsius.format(celsius: nil), "Unavailable")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(celsius: nil), "Unavailable")
    }

    // MARK: - ViewModel Integration (Settings, Login Item, Sleep/Wake, Persistence)

    @MainActor
    func testViewModelPreferencesRestoreAndHistoryActions() throws {
        let t0 = Date()
        let status = BatteryStatus(
            percentage: 70,
            chargingState: .discharging,
            powerSource: .battery,
            isBatteryPresent: true,
            temperatureCelsius: 30.0,
            lastUpdated: t0
        )

        let batteryService = StubBatteryService(result: .success(status))
        let historyStore = try SQLiteBatteryHistoryStore(fileURL: nil)
        let prefsStore = InMemoryPreferencesStore()
        let loginService = MockLoginItemService()
        let lifecycle = MockLifecycleObserver()

        let vm = BatteryMenuBarViewModel(
            service: batteryService,
            historyStore: historyStore,
            preferencesStore: prefsStore,
            loginItemService: loginService,
            lifecycleObserver: lifecycle
        )

        XCTAssertEqual(vm.totalStoredRecords, 1)
        XCTAssertEqual(vm.temperatureText, "30.0 °C")

        vm.setTemperatureUnit(.fahrenheit)
        XCTAssertEqual(vm.temperatureText, "86.0 °F")

        vm.setMenuBarDisplayMode(.iconOnly)
        XCTAssertEqual(vm.menuBarDisplayMode, .iconOnly)

        vm.setRefreshInterval(.thirtySeconds)
        XCTAssertEqual(vm.preferences.refreshInterval, .thirtySeconds)

        vm.setHistorySamplingInterval(.fifteenMinutes)
        XCTAssertEqual(vm.preferences.historySamplingInterval, .fifteenMinutes)

        vm.setRetentionPeriod(.sevenDays)
        XCTAssertEqual(vm.preferences.retentionPeriod, .sevenDays)

        // Launch at login toggle
        vm.setLaunchAtLogin(true)
        XCTAssertTrue(vm.isLaunchAtLoginEnabled)
        XCTAssertNil(vm.loginItemErrorMessage)

        // Restore defaults preserves stored history
        vm.restoreDefaultPreferences()
        XCTAssertEqual(vm.preferences, .default)
        XCTAssertEqual(vm.temperatureText, "30.0 °C")
        XCTAssertEqual(vm.totalStoredRecords, 1)

        // Export CSV returns real stored record
        let exported = try vm.exportHistoryCSV().get()
        XCTAssertEqual(exported.count, 1)
        XCTAssertTrue(exported.csv.contains("70"))

        // Clear history empties store
        try vm.clearHistory().get()
        XCTAssertEqual(vm.totalStoredRecords, 0)

        // Error handling on login item toggle
        loginService.errorToThrow = NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Denied"])
        vm.setLaunchAtLogin(false)
        XCTAssertNotNil(vm.loginItemErrorMessage)
    }

    @MainActor
    func testViewModelRecordsSleepAndWakeEvents() async throws {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let batteryService = StubBatteryService(
            result: .success(
                BatteryStatus(
                    percentage: 80,
                    chargingState: .discharging,
                    powerSource: .battery,
                    isBatteryPresent: true,
                    lastUpdated: t0
                )
            )
        )
        let historyStore = try SQLiteBatteryHistoryStore(fileURL: nil)
        let lifecycle = MockLifecycleObserver()

        let vm = BatteryMenuBarViewModel(
            service: batteryService,
            historyStore: historyStore,
            preferencesStore: InMemoryPreferencesStore(),
            loginItemService: MockLoginItemService(),
            lifecycleObserver: lifecycle
        )

        batteryService.result = .success(
            BatteryStatus(
                percentage: 80,
                chargingState: .discharging,
                powerSource: .battery,
                isBatteryPresent: true,
                lastUpdated: t0.addingTimeInterval(30)
            )
        )
        lifecycle.simulateSleep()
        await Task.yield()
        await Task.yield()

        batteryService.result = .success(
            BatteryStatus(
                percentage: 78,
                chargingState: .discharging,
                powerSource: .battery,
                isBatteryPresent: true,
                lastUpdated: t0.addingTimeInterval(3_600)
            )
        )
        lifecycle.simulateWake()
        await Task.yield()
        await Task.yield()

        let records = try historyStore.fetchRecords(from: nil, to: nil).get()
        XCTAssertEqual(records.map(\.eventType), [.sample, .sleep, .wake])
        XCTAssertNotEqual(vm.appVersionText, "")
    }
}
