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

    // MARK: - Temperature & Multi-Layout Regression Tests

    func testTemperatureParsingMatchesRealIntelAndAppleSiliconLayouts() {
        // Apple Silicon BatteryData.Temperature (centi-Celsius: 3750 == 37.5 °C)
        let baseDesc: [String: Any] = [
            "Type": "InternalBattery",
            "Is Present": true,
            "Current Capacity": 80,
            "Max Capacity": 100,
            "Power Source State": "AC Power"
        ]

        let packLayoutStatus = IOKitBatteryService.parseStatus(
            from: baseDesc,
            registryProperties: ["Voltage": 12_000, "CycleCount": 561],
            packBatteryData: [
                "Temperature": 3_750,
                "DesignCapacity": 8_694,
                "NominalChargeCapacity": 7_048,
                "AppleRawMaxCapacity": 6_804
            ]
        )
        XCTAssertEqual(packLayoutStatus.temperatureCelsius ?? 0, 37.5, accuracy: 0.01)
        XCTAssertEqual(packLayoutStatus.formattedTemperature, "37.5 °C")
        XCTAssertEqual(packLayoutStatus.designCapacityMAh, 8_694)
        // NominalChargeCapacity preferred over AppleRawMaxCapacity
        XCTAssertEqual(packLayoutStatus.fullChargeCapacityMAh, 7_048)
        XCTAssertEqual(packLayoutStatus.healthPercentage, 81)

        // Apple Silicon top-level Temperature (centi-Celsius: 3125 == 31.25 °C)
        let modernTopLevelStatus = IOKitBatteryService.parseStatus(
            from: baseDesc,
            registryProperties: ["Temperature": 3_125]
        )
        XCTAssertEqual(modernTopLevelStatus.temperatureCelsius ?? 0, 31.25, accuracy: 0.01)

        // Legacy Intel top-level Temperature (centi-Kelvin: 30455 == 31.4 °C)
        let intelStatus = IOKitBatteryService.parseStatus(
            from: baseDesc,
            registryProperties: ["Temperature": 30_455]
        )
        XCTAssertEqual(intelStatus.temperatureCelsius ?? 0, 31.4, accuracy: 0.01)

        // VirtualTemperature fallback (centi-Celsius: 2985 == 29.85 °C)
        let virtualStatus = IOKitBatteryService.parseStatus(
            from: baseDesc,
            registryProperties: ["VirtualTemperature": 2_985]
        )
        XCTAssertEqual(virtualStatus.temperatureCelsius ?? 0, 29.85, accuracy: 0.01)

        // Out-of-range / invalid values return nil
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: 0, encoding: .centiCelsius))
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: 15_000, encoding: .centiCelsius))
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: 50_000, encoding: .autoDetectTopLevel))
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
        XCTAssertNil(store.databaseSizeBytes())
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

    // MARK: - Analytics & Gap Detection Across All Sampling Intervals

    func testMaxContinuousGapSupportsAllSamplingIntervals() {
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: 60), 180)
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: 300), 750)
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: 900), 2_250)
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: 1_800), 4_500)
        // Invalid values fall back safely to 300s * 2.5 = 750s
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: 0), 750)
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: -10), 750)
        XCTAssertEqual(BatteryAnalyticsCalculator.maxContinuousGap(for: .nan), 750)
    }

    func testThirtyMinuteSamplingStaysContinuousAndSplitsOnRealGap() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let records: [HistoricalBatteryRecord] = [
            HistoricalBatteryRecord(timestamp: t0, eventType: .sample, percentage: 50, chargingState: .charging, powerSource: .acPower, netPowerWatts: 25.0),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(1_800), eventType: .sample, percentage: 68, chargingState: .charging, powerSource: .acPower, netPowerWatts: 22.0),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(3_600), eventType: .sample, percentage: 82, chargingState: .charging, powerSource: .acPower, netPowerWatts: 16.0),
            // 2-hour outage (> 75 min max gap for 30-min sampling)
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(10_800), eventType: .sample, percentage: 79, chargingState: .discharging, powerSource: .battery, netPowerWatts: -10.0)
        ]

        let summary = BatteryAnalyticsCalculator.summarize(
            records: records,
            range: .twentyFourHours,
            expectedSamplingInterval: HistorySamplingInterval.thirtyMinutes.seconds
        )

        XCTAssertEqual(summary.gapCount, 1)
        XCTAssertEqual(Set(summary.percentagePoints.map(\.segmentID)).count, 2)
        XCTAssertEqual(summary.sessions.count, 1)
        XCTAssertEqual(summary.totalChargingDuration ?? 0, 3_600, accuracy: 0.1)
    }

    func testDownsamplePreservesExtremaSegmentsAndRealValues() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var points: [ChartPoint<Double>] = []
        for i in 0..<1_000 {
            let value: Double
            if i == 250 { value = 48.0 }      // real peak spike
            else if i == 600 { value = -29.0 } // real deep draw
            else { value = -10.0 }
            let segment = i < 500 ? 0 : 1
            points.append(
                ChartPoint(
                    id: "p-\(i)",
                    timestamp: t0.addingTimeInterval(Double(i) * 60),
                    value: value,
                    segmentID: segment,
                    chargingState: value >= 0 ? .charging : .discharging
                )
            )
        }

        let inputIDs = Set(points.map(\.id))
        let downsampled = BatteryAnalyticsCalculator.downsample(points, maxPoints: 120)

        XCTAssertLessThan(downsampled.count, 160)
        XCTAssertTrue(Set(downsampled.map(\.id)).isSubset(of: inputIDs))
        XCTAssertEqual(Set(downsampled.map(\.segmentID)), Set([0, 1]))
        XCTAssertTrue(downsampled.contains { $0.value == 48.0 })
        XCTAssertTrue(downsampled.contains { $0.value == -29.0 })
    }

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
            HistoricalBatteryRecord(timestamp: t0, eventType: .sample, percentage: 50, chargingState: .charging, powerSource: .acPower, netPowerWatts: 20.0, healthPercentage: 92, fullChargeCapacityMAh: 4_600),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(600), eventType: .sample, percentage: 58, chargingState: .charging, powerSource: .acPower, netPowerWatts: 28.5, healthPercentage: 92, fullChargeCapacityMAh: 4_600),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(1_200), eventType: .sample, percentage: 65, chargingState: .charging, powerSource: .acPower, netPowerWatts: 18.0, healthPercentage: 92, fullChargeCapacityMAh: 4_600),
            // Large gap (2 hours > 750s max gap for 5-min sampling) + wake event
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(8_400), eventType: .wake, percentage: 64, chargingState: .discharging, powerSource: .battery, netPowerWatts: -10.0, healthPercentage: 91, fullChargeCapacityMAh: 4_550),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(9_000), eventType: .sample, percentage: 62, chargingState: .discharging, powerSource: .battery, netPowerWatts: -16.0, healthPercentage: 91, fullChargeCapacityMAh: 4_550),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(9_600), eventType: .sample, percentage: 60, chargingState: .discharging, powerSource: .battery, netPowerWatts: -12.0, healthPercentage: 91, fullChargeCapacityMAh: 4_550),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(10_200), eventType: .sample, percentage: 58, chargingState: .discharging, powerSource: .battery, netPowerWatts: -10.0, healthPercentage: 91, fullChargeCapacityMAh: 4_550)
        ]

        let summary = BatteryAnalyticsCalculator.summarize(
            records: records,
            range: .twentyFourHours,
            expectedSamplingInterval: 300
        )

        XCTAssertEqual(summary.recordCount, 7)
        XCTAssertEqual(summary.gapCount, 1)
        XCTAssertEqual(Set(summary.percentagePoints.map(\.segmentID)).count, 2)
        XCTAssertEqual(summary.sessions.count, 2)
        XCTAssertEqual(summary.totalChargingDuration ?? 0, 1_200, accuracy: 0.1)
        XCTAssertEqual(summary.averageChargingSessionDuration ?? 0, 1_200, accuracy: 0.1)
        XCTAssertEqual(summary.peakChargingWatts ?? 0, 28.5, accuracy: 0.001)
        XCTAssertEqual(summary.peakDischargingWatts ?? 0, -16.0, accuracy: 0.001)
        XCTAssertEqual(summary.averageDischargeWatts ?? 0, -12.0, accuracy: 0.001)
        XCTAssertEqual(summary.averageDischargePercentPerHour ?? 0, 12.0, accuracy: 0.01)
        XCTAssertEqual(summary.healthPoints.count, 7)
        XCTAssertEqual(summary.capacityPoints.count, 7)
    }

    func testAnalyticsDoesNotCreateSessionFromSinglePointOrAcrossSleep() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let records: [HistoricalBatteryRecord] = [
            HistoricalBatteryRecord(timestamp: t0, eventType: .sample, percentage: 80, chargingState: .charging, powerSource: .acPower, netPowerWatts: 20.0),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(60), eventType: .sleep, percentage: 81, chargingState: .charging, powerSource: .acPower, netPowerWatts: 18.0),
            HistoricalBatteryRecord(timestamp: t0.addingTimeInterval(120), eventType: .wake, percentage: 81, chargingState: .charging, powerSource: .acPower, netPowerWatts: 15.0)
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

    // MARK: - ViewModel Async Storage Integration

    @MainActor
    func testViewModelPreferencesRestoreAndAsyncHistoryActions() async throws {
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

        vm.flushStorageForTesting()
        await Task.yield()
        await Task.yield()

        XCTAssertEqual(try historyStore.recordCount().get(), 1)
        XCTAssertEqual(vm.temperatureText, "30.0 °C")

        vm.setTemperatureUnit(.fahrenheit)
        XCTAssertEqual(vm.temperatureText, "86.0 °F")

        vm.setMenuBarDisplayMode(.iconOnly)
        XCTAssertEqual(vm.menuBarDisplayMode, .iconOnly)

        vm.setRefreshInterval(.thirtySeconds)
        XCTAssertEqual(vm.preferences.refreshInterval, .thirtySeconds)

        vm.setHistorySamplingInterval(.thirtyMinutes)
        XCTAssertEqual(vm.preferences.historySamplingInterval, .thirtyMinutes)

        vm.setRetentionPeriod(.sevenDays)
        XCTAssertEqual(vm.preferences.retentionPeriod, .sevenDays)

        vm.setLaunchAtLogin(true)
        XCTAssertTrue(vm.isLaunchAtLoginEnabled)
        XCTAssertNil(vm.loginItemErrorMessage)

        vm.restoreDefaultPreferences()
        vm.flushStorageForTesting()
        await Task.yield()
        XCTAssertEqual(vm.preferences, .default)
        XCTAssertEqual(vm.temperatureText, "30.0 °C")
        XCTAssertEqual(try historyStore.recordCount().get(), 1)

        let exported = try await vm.exportHistoryCSVAsync().get()
        XCTAssertEqual(exported.count, 1)
        XCTAssertTrue(exported.csv.contains("70"))

        try await vm.clearHistoryAsync().get()
        vm.flushStorageForTesting()
        await Task.yield()
        XCTAssertEqual(try historyStore.recordCount().get(), 0)

        loginService.errorToThrow = NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Denied"])
        vm.setLaunchAtLogin(false)
        XCTAssertNotNil(vm.loginItemErrorMessage)
    }

    @MainActor
    func testViewModelRecordsSleepAndWakeEvents() async throws {
        let t0 = Date()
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

        vm.flushStorageForTesting()
        await Task.yield()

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
        vm.flushStorageForTesting()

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
        vm.flushStorageForTesting()

        let records = try historyStore.fetchRecords(from: nil, to: nil).get()
        XCTAssertEqual(records.map(\.eventType), [.sample, .sleep, .wake])
        XCTAssertNotEqual(vm.appVersionText, "")
    }
}
