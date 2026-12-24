import Foundation
import IOKit.ps
import XCTest
@testable import BatteryGuardian

private final class MockBatteryService: BatteryMonitoring {
    var nextResult: Result<BatteryStatus, BatteryServiceError>
    private(set) var startMonitoringCallCount = 0
    private(set) var stopMonitoringCallCount = 0
    private var onChange: (@Sendable () -> Void)?

    init(initialResult: Result<BatteryStatus, BatteryServiceError>) {
        self.nextResult = initialResult
    }

    func readBatteryStatus() -> Result<BatteryStatus, BatteryServiceError> {
        nextResult
    }

    func startMonitoring(onChange: @escaping @Sendable () -> Void) {
        startMonitoringCallCount += 1
        self.onChange = onChange
    }

    func stopMonitoring() {
        stopMonitoringCallCount += 1
        onChange = nil
    }

    func emitChange() {
        onChange?()
    }
}

private final class IsolatedPreferencesStore: PreferencesStoring {
    var value: AppPreferences = .default
    func load() -> AppPreferences { value }
    func save(_ preferences: AppPreferences) { value = preferences }
}

private final class NoOpLoginItemService: LoginItemManaging {
    var status: LoginItemStatus = .disabled
    func setEnabled(_ enabled: Bool) throws {
        status = enabled ? .enabled : .disabled
    }
}

private final class NoOpLifecycleObserver: SystemPowerLifecycleObserving {
    func startObserving(onWillSleep: @escaping @Sendable () -> Void, onDidWake: @escaping @Sendable () -> Void) {}
    func stopObserving() {}
}

final class BatteryMenuBarViewModelTests: XCTestCase {
    @MainActor
    private func makeViewModel(
        service: BatteryMonitoring,
        samplingInterval: TimeInterval? = nil
    ) -> BatteryMenuBarViewModel {
        BatteryMenuBarViewModel(
            service: service,
            historyStore: nil,
            preferencesStore: IsolatedPreferencesStore(),
            loginItemService: NoOpLoginItemService(),
            lifecycleObserver: NoOpLifecycleObserver(),
            samplingInterval: samplingInterval
        )
    }

    func testParseChargingBatteryDescription() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 76,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSIsChargedKey: false,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSTimeToFullChargeKey: 48,
            kIOPSBatteryHealthConditionKey: "Normal",
            kIOPSBatteryHealthKey: "Good"
        ]

        let registry: [String: Any] = [
            "ExternalConnected": true,
            "Voltage": 12_000,
            "InstantAmperage": 2_000,
            "DesignCapacity": 5_000,
            "AppleRawMaxCapacity": 4_600,
            "CycleCount": 142,
            "Temperature": 30_455,
            "AdapterDetails": ["Watts": 67]
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry, now: now)

        XCTAssertEqual(status.percentage, 76)
        XCTAssertEqual(status.formattedPercentage, "76%")
        XCTAssertEqual(status.chargingState, .charging)
        XCTAssertEqual(status.powerSource, .acPower)
        XCTAssertTrue(status.isBatteryPresent)
        XCTAssertEqual(status.isChargerConnected, true)
        XCTAssertEqual(status.chargerStatusText, "Connected")
        XCTAssertEqual(status.adapterWatts, 67)
        XCTAssertEqual(status.formattedAdapterWatts, "67 W")
        XCTAssertEqual(status.netPowerWatts ?? 0, 24.0, accuracy: 0.001)
        XCTAssertEqual(status.formattedNetPower, "+24.0 W")
        XCTAssertEqual(status.voltageMillivolts, 12_000)
        XCTAssertEqual(status.formattedVoltage, "12.00 V")
        XCTAssertEqual(status.amperageMilliamps, 2_000)
        XCTAssertEqual(status.formattedAmperage, "+2,000 mA")
        XCTAssertEqual(status.formattedAmperageSubtitle, "+2.00 A battery current")
        XCTAssertEqual(status.powerFlowDirection, .intoBattery)
        XCTAssertEqual(status.timeToFullMinutes, 48)
        XCTAssertEqual(status.formattedTimeToFull, "48m")
        XCTAssertNil(status.timeToEmptyMinutes)
        XCTAssertEqual(status.healthPercentage, 92)
        XCTAssertEqual(status.formattedHealthPercentage, "92%")
        XCTAssertEqual(status.degradationPercentage ?? -1, 8.0, accuracy: 0.01)
        XCTAssertEqual(status.formattedDegradationPercentage, "8.0%")
        XCTAssertEqual(status.capacityLossMAh, 400)
        XCTAssertEqual(status.formattedCapacityLoss, "400 mAh")
        XCTAssertEqual(status.formattedDesignCapacity, "5,000 mAh")
        XCTAssertEqual(status.formattedFullChargeCapacity, "4,600 mAh")
        XCTAssertEqual(status.cycleCount, 142)
        XCTAssertEqual(status.formattedCycleCount, "142")
        XCTAssertEqual(status.batteryCondition, "Normal")
        XCTAssertEqual(status.formattedCondition, "Normal")
        XCTAssertEqual(status.temperatureCelsius ?? 0, 31.4, accuracy: 0.01)
        XCTAssertEqual(status.formattedTemperature, "31.4 °C")
        XCTAssertEqual(status.symbolName, "battery.100percent.bolt")
        XCTAssertEqual(status.lastUpdated, now)
    }

    func testParseDischargingWrappedNegativeAmperage() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 4200,
            kIOPSMaxCapacityKey: 5000,
            kIOPSIsChargingKey: false,
            kIOPSIsChargedKey: false,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSTimeToEmptyKey: 315
        ]

        let wrappedNegative = UInt64(bitPattern: Int64(-1_000))
        let registry: [String: Any] = [
            "ExternalConnected": false,
            "Voltage": 11_500,
            "Amperage": NSNumber(value: wrappedNegative)
        ]

        let staleAdapter: [String: Any] = [kIOPSPowerAdapterWattsKey: 96]

        let status = IOKitBatteryService.parseStatus(
            from: description,
            registryProperties: registry,
            externalAdapterDetails: staleAdapter
        )

        XCTAssertEqual(status.percentage, 84)
        XCTAssertEqual(status.formattedPercentage, "84%")
        XCTAssertEqual(status.chargingState, .discharging)
        XCTAssertEqual(status.powerSource, .battery)
        XCTAssertEqual(status.isChargerConnected, false)
        XCTAssertEqual(status.chargerStatusText, "Not Connected")
        XCTAssertNil(status.adapterWatts)
        XCTAssertEqual(status.formattedAdapterWatts, "Unavailable")
        XCTAssertEqual(status.amperageMilliamps, -1_000)
        XCTAssertEqual(status.formattedAmperage, "-1,000 mA")
        XCTAssertEqual(status.netPowerWatts ?? 0, -11.5, accuracy: 0.001)
        XCTAssertEqual(status.formattedNetPower, "-11.5 W")
        XCTAssertEqual(status.powerFlowDirection, .fromBattery)
        XCTAssertEqual(status.timeToEmptyMinutes, 315)
        XCTAssertEqual(status.formattedTimeToEmpty, "5h 15m")
        XCTAssertNil(status.timeToFullMinutes)
        XCTAssertEqual(status.symbolName, "battery.75percent")
    }

    func testAdapterWattsFallbackFromExternalAdapterDetailsAndDistinctFromBatteryPower() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 55,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue
        ]

        let registry: [String: Any] = [
            "ExternalConnected": true,
            "Voltage": 12_000,
            "InstantAmperage": 1_500
        ]

        let externalAdapter: [String: Any] = [
            kIOPSPowerAdapterWattsKey: 140
        ]

        let status = IOKitBatteryService.parseStatus(
            from: description,
            registryProperties: registry,
            externalAdapterDetails: externalAdapter
        )

        XCTAssertEqual(status.adapterWatts, 140)
        XCTAssertEqual(status.formattedAdapterWatts, "140 W")
        XCTAssertEqual(status.netPowerWatts ?? 0, 18.0, accuracy: 0.001)
        XCTAssertEqual(status.formattedNetPower, "+18.0 W")
        XCTAssertNotEqual(Double(status.adapterWatts ?? 0), status.netPowerWatts)
    }

    func testAppleSiliconMaxCapacity100IsNotUsedForHealth() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 57,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let registry: [String: Any] = [
            "MaxCapacity": 100,
            "DesignCapacity": 4_629
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry)

        XCTAssertNil(status.fullChargeCapacityMAh)
        XCTAssertFalse(status.hasComparableCapacities)
        XCTAssertNil(status.healthPercentage)
        XCTAssertNil(status.degradationPercentage)
        XCTAssertNil(status.capacityLossMAh)
        XCTAssertEqual(status.formattedHealthPercentage, "Unavailable")
        XCTAssertEqual(status.formattedDegradationPercentage, "Unavailable")
        XCTAssertEqual(status.formattedCapacityLoss, "Unavailable")
    }

    func testIncomparableCapacitiesDoNotProduceHealthOrDegradation() {
        XCTAssertFalse(BatteryStatus.areComparableCapacities(designMAh: 5_000, fullChargeMAh: 90))
        XCTAssertFalse(BatteryStatus.areComparableCapacities(designMAh: 100, fullChargeMAh: 100))
        XCTAssertFalse(BatteryStatus.areComparableCapacities(designMAh: 0, fullChargeMAh: 4_500))
        XCTAssertTrue(BatteryStatus.areComparableCapacities(designMAh: 5_000, fullChargeMAh: 4_600))
    }

    func testNewBatteryAboveDesignCapacityClampsHealthAndDegradation() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 95,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let registry: [String: Any] = [
            "DesignCapacity": 5_000,
            "AppleRawMaxCapacity": 5_080
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry)

        XCTAssertEqual(status.healthPercentage, 100)
        XCTAssertEqual(status.degradationPercentage ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(status.capacityLossMAh, 0)
        XCTAssertEqual(status.formattedDegradationPercentage, "0.0%")
    }

    func testParseNestedBatteryDataDictionary() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 60,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let registry: [String: Any] = [
            "MaxCapacity": 100,
            "BatteryData": [
                "DesignCapacity": 5_000,
                "NominalChargeCapacity": 4_400,
                "CycleCount": 88
            ]
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry)

        XCTAssertEqual(status.designCapacityMAh, 5_000)
        XCTAssertEqual(status.fullChargeCapacityMAh, 4_400)
        XCTAssertEqual(status.healthPercentage, 88)
        XCTAssertEqual(status.degradationPercentage ?? -1, 12.0, accuracy: 0.01)
        XCTAssertEqual(status.cycleCount, 88)
    }

    func testBatteryConditionFallbackAndWhitespaceHandling() {
        let fallbackDesc: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 70,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSBatteryHealthConditionKey: "   ",
            kIOPSBatteryHealthKey: "Good"
        ]

        let fallbackStatus = IOKitBatteryService.parseStatus(from: fallbackDesc)
        XCTAssertEqual(fallbackStatus.batteryCondition, "Good")
        XCTAssertEqual(fallbackStatus.formattedCondition, "Good")

        let missingDesc: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 70,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let missingStatus = IOKitBatteryService.parseStatus(from: missingDesc)
        XCTAssertNil(missingStatus.batteryCondition)
        XCTAssertEqual(missingStatus.formattedCondition, "Unavailable")
    }

    func testTemperatureParsingValidatesRangeAndConvertsCentiKelvin() {
        XCTAssertEqual(IOKitBatteryService.parseTemperatureCelsius(from: 30_015) ?? 0, 27.0, accuracy: 0.01)
        XCTAssertEqual(IOKitBatteryService.parseTemperatureCelsius(from: 31_315) ?? 0, 40.0, accuracy: 0.01)
        XCTAssertEqual(IOKitBatteryService.parseTemperatureCelsius(from: 3_750) ?? 0, 37.5, accuracy: 0.01)
        XCTAssertEqual(IOKitBatteryService.parseTemperatureCelsius(from: 100) ?? 0, 1.0, accuracy: 0.01)
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: 0))
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: -500))
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: 60_000))
        XCTAssertNil(IOKitBatteryService.parseTemperatureCelsius(from: nil))
    }

    func testSentinelTimeEstimatesReturnUnavailable() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 50,
            kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSTimeToEmptyKey: -1
        ]

        let registry: [String: Any] = [
            "AvgTimeToEmpty": 65_535,
            "TimeRemaining": 65_535
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry)

        XCTAssertNil(status.timeToEmptyMinutes)
        XCTAssertEqual(status.formattedTimeToEmpty, "Unavailable")
        XCTAssertNil(status.timeToFullMinutes)
        XCTAssertEqual(status.formattedTimeToFull, "Unavailable")
    }

    func testParseFullyChargedBatteryDescription() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 100,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: false,
            kIOPSIsChargedKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description)

        XCTAssertEqual(status.percentage, 100)
        XCTAssertEqual(status.chargingState, .charged)
        XCTAssertEqual(status.powerSource, .acPower)
        XCTAssertTrue(status.chargingState.isPluggedIn)
        XCTAssertEqual(status.powerFlowDirection, .idle)
        XCTAssertEqual(status.symbolName, "battery.100percent")
    }

    func testParsePluggedInNotChargingDescription() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 80,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: false,
            kIOPSIsChargedKey: false,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description)

        XCTAssertEqual(status.percentage, 80)
        XCTAssertEqual(status.chargingState, .notCharging)
        XCTAssertEqual(status.chargingState.displayText, "Plugged In · Not Charging")
        XCTAssertEqual(status.powerFlowDirection, .idle)
    }

    func testParseMissingCapacityProducesNoPlaceholderPercentage() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description)

        XCTAssertNil(status.percentage)
        XCTAssertEqual(status.formattedPercentage, "--")
        XCTAssertNil(status.netPowerWatts)
        XCTAssertEqual(status.formattedNetPower, "Unavailable")
        XCTAssertNil(status.voltageMillivolts)
        XCTAssertEqual(status.formattedVoltage, "Unavailable")
        XCTAssertNil(status.amperageMilliamps)
        XCTAssertEqual(status.formattedAmperage, "Unavailable")
        XCTAssertNil(status.healthPercentage)
        XCTAssertEqual(status.formattedHealthPercentage, "Unavailable")
        XCTAssertNil(status.degradationPercentage)
        XCTAssertEqual(status.formattedDegradationPercentage, "Unavailable")
        XCTAssertNil(status.temperatureCelsius)
        XCTAssertEqual(status.formattedTemperature, "Unavailable")
        XCTAssertEqual(status.chargingState, .discharging)
    }

    func testParseZeroMaxCapacityProducesNilPercentage() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 50,
            kIOPSMaxCapacityKey: 0,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description)

        XCTAssertNil(status.percentage)
        XCTAssertEqual(status.formattedPercentage, "--")
    }

    @MainActor
    func testViewModelLoadsInitialStatusRecordsSampleAndStartsMonitoring() {
        let initial = BatteryStatus(
            percentage: 64,
            chargingState: .discharging,
            powerSource: .battery,
            isBatteryPresent: true,
            isChargerConnected: false,
            netPowerWatts: -9.2,
            timeToEmptyMinutes: 250,
            healthPercentage: 91,
            degradationPercentage: 9.0,
            voltageMillivolts: 11_420,
            amperageMilliamps: -805,
            designCapacityMAh: 5_000,
            fullChargeCapacityMAh: 4_550,
            cycleCount: 210,
            batteryCondition: "Normal",
            temperatureCelsius: 29.8,
            lastUpdated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let service = MockBatteryService(initialResult: .success(initial))

        let viewModel = makeViewModel(service: service)

        XCTAssertEqual(viewModel.status, initial)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.menuBarPercentageText, "64%")
        XCTAssertEqual(viewModel.chargingStatusText, "On Battery")
        XCTAssertEqual(viewModel.powerSourceText, "Battery Power")
        XCTAssertEqual(viewModel.netPowerText, "-9.2 W")
        XCTAssertEqual(viewModel.adapterWattsText, "Unavailable")
        XCTAssertEqual(viewModel.voltageText, "11.42 V")
        XCTAssertEqual(viewModel.amperageText, "-805 mA")
        XCTAssertEqual(viewModel.timeToEmptyText, "4h 10m")
        XCTAssertEqual(viewModel.timeToFullText, "Unavailable")
        XCTAssertEqual(viewModel.chargerStatusText, "Not Connected")
        XCTAssertEqual(viewModel.healthPercentageText, "91%")
        XCTAssertEqual(viewModel.degradationPercentageText, "9.0%")
        XCTAssertEqual(viewModel.designCapacityText, "5,000 mAh")
        XCTAssertEqual(viewModel.fullChargeCapacityText, "4,550 mAh")
        XCTAssertEqual(viewModel.cycleCountText, "210")
        XCTAssertEqual(viewModel.batteryConditionText, "Normal")
        XCTAssertEqual(viewModel.temperatureText, "29.8 °C")
        XCTAssertEqual(viewModel.powerFlowDirection, .fromBattery)
        XCTAssertEqual(viewModel.liveSamples.count, 1)
        XCTAssertEqual(viewModel.powerSamples.count, 1)
        XCTAssertEqual(viewModel.minPowerWatts ?? 0, -9.2, accuracy: 0.001)
        XCTAssertEqual(viewModel.maxPowerWatts ?? 0, -9.2, accuracy: 0.001)
        XCTAssertEqual(service.startMonitoringCallCount, 1)
    }

    @MainActor
    func testViewModelClearsStatusWhenBatteryUnavailable() {
        let initial = BatteryStatus(
            percentage: 50,
            chargingState: .discharging,
            powerSource: .battery,
            isBatteryPresent: true,
            lastUpdated: .now
        )
        let service = MockBatteryService(initialResult: .success(initial))
        let viewModel = makeViewModel(service: service)

        service.nextResult = .failure(.batteryInfoUnavailable)
        viewModel.refresh()

        XCTAssertNil(viewModel.status)
        XCTAssertEqual(viewModel.menuBarPercentageText, "--")
        XCTAssertEqual(viewModel.chargingStatusText, "Unavailable")
        XCTAssertEqual(viewModel.netPowerText, "Unavailable")
        XCTAssertEqual(viewModel.adapterWattsText, "Unavailable")
        XCTAssertEqual(viewModel.voltageText, "Unavailable")
        XCTAssertEqual(viewModel.amperageText, "Unavailable")
        XCTAssertEqual(viewModel.healthPercentageText, "Unavailable")
        XCTAssertEqual(viewModel.degradationPercentageText, "Unavailable")
        XCTAssertEqual(viewModel.designCapacityText, "Unavailable")
        XCTAssertEqual(viewModel.fullChargeCapacityText, "Unavailable")
        XCTAssertEqual(viewModel.cycleCountText, "Unavailable")
        XCTAssertEqual(viewModel.batteryConditionText, "Unavailable")
        XCTAssertEqual(viewModel.temperatureText, "Unavailable")
        XCTAssertEqual(viewModel.chargerStatusText, "Unavailable")
        XCTAssertEqual(viewModel.powerFlowDirection, .unavailable)
        XCTAssertEqual(viewModel.errorMessage, BatteryServiceError.batteryInfoUnavailable.errorDescription)
    }

    @MainActor
    func testViewModelTracksPowerMinAndMaxAcrossSamples() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let service = MockBatteryService(
            initialResult: .success(
                BatteryStatus(
                    percentage: 40,
                    chargingState: .discharging,
                    powerSource: .battery,
                    isBatteryPresent: true,
                    netPowerWatts: -12.0,
                    lastUpdated: start
                )
            )
        )
        let viewModel = makeViewModel(service: service)

        service.nextResult = .success(
            BatteryStatus(
                percentage: 41,
                chargingState: .charging,
                powerSource: .acPower,
                isBatteryPresent: true,
                netPowerWatts: 28.5,
                lastUpdated: start.addingTimeInterval(15)
            )
        )
        viewModel.refresh()

        service.nextResult = .success(
            BatteryStatus(
                percentage: 42,
                chargingState: .charging,
                powerSource: .acPower,
                isBatteryPresent: true,
                netPowerWatts: 19.0,
                lastUpdated: start.addingTimeInterval(30)
            )
        )
        viewModel.refresh()

        XCTAssertEqual(viewModel.powerSamples.count, 3)
        XCTAssertEqual(viewModel.minPowerWatts ?? 0, -12.0, accuracy: 0.001)
        XCTAssertEqual(viewModel.maxPowerWatts ?? 0, 28.5, accuracy: 0.001)
    }

    @MainActor
    func testViewModelUpdatesOnPowerSourceNotification() async {
        let initial = BatteryStatus(
            percentage: 42,
            chargingState: .discharging,
            powerSource: .battery,
            isBatteryPresent: true,
            lastUpdated: .now
        )
        let updated = BatteryStatus(
            percentage: 43,
            chargingState: .charging,
            powerSource: .acPower,
            isBatteryPresent: true,
            netPowerWatts: 18.4,
            lastUpdated: .now
        )
        let service = MockBatteryService(initialResult: .success(initial))
        let viewModel = makeViewModel(service: service)

        service.nextResult = .success(updated)
        service.emitChange()
        await Task.yield()
        await Task.yield()

        XCTAssertEqual(viewModel.status, updated)
        XCTAssertEqual(viewModel.menuBarPercentageText, "43%")
        XCTAssertEqual(viewModel.chargingStatusText, "Charging")
        XCTAssertEqual(viewModel.netPowerText, "+18.4 W")
        XCTAssertEqual(viewModel.liveSamples.count, 2)
    }

    @MainActor
    func testViewModelCapsLiveSamplesBuffer() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let service = MockBatteryService(
            initialResult: .success(
                BatteryStatus(
                    percentage: 50,
                    chargingState: .discharging,
                    powerSource: .battery,
                    isBatteryPresent: true,
                    lastUpdated: start
                )
            )
        )
        let viewModel = makeViewModel(service: service)

        for i in 1...(BatteryMenuBarViewModel.maxLiveSamples + 25) {
            service.nextResult = .success(
                BatteryStatus(
                    percentage: 50,
                    chargingState: .discharging,
                    powerSource: .battery,
                    isBatteryPresent: true,
                    lastUpdated: start.addingTimeInterval(Double(i) * 10.0)
                )
            )
            viewModel.refresh()
        }

        XCTAssertEqual(viewModel.liveSamples.count, BatteryMenuBarViewModel.maxLiveSamples)
    }

    @MainActor
    func testViewModelDashboardVisibilityAndStopMonitoring() {
        let service = MockBatteryService(initialResult: .failure(.batteryInfoUnavailable))
        let viewModel = makeViewModel(service: service, samplingInterval: 60)

        viewModel.setDashboardVisible(true)
        XCTAssertTrue(viewModel.isDashboardVisible)

        viewModel.setDashboardVisible(false)
        XCTAssertFalse(viewModel.isDashboardVisible)

        viewModel.stopMonitoring()
        viewModel.stopMonitoring()
        XCTAssertEqual(service.stopMonitoringCallCount, 1)
    }

    func testDashboardSectionsMatchSpecification() {
        XCTAssertEqual(
            DashboardSection.allCases.map(\.title),
            ["Overview", "Battery Health", "Analytics", "Charging", "Settings"]
        )
    }

    func testBatterySymbolRanges() {
        let cases: [(Int, String)] = [
            (100, "battery.100percent"),
            (88, "battery.100percent"),
            (87, "battery.75percent"),
            (63, "battery.75percent"),
            (62, "battery.50percent"),
            (38, "battery.50percent"),
            (37, "battery.25percent"),
            (13, "battery.25percent"),
            (12, "battery.0percent"),
            (0, "battery.0percent")
        ]

        for (percentage, expectedSymbol) in cases {
            let status = BatteryStatus(
                percentage: percentage,
                chargingState: .discharging,
                powerSource: .battery,
                isBatteryPresent: true,
                lastUpdated: .now
            )
            XCTAssertEqual(status.symbolName, expectedSymbol, "Unexpected symbol for \(percentage)%")
        }
    }
}
