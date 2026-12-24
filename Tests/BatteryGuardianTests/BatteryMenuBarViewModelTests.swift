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

final class BatteryMenuBarViewModelTests: XCTestCase {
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
            kIOPSTimeToFullChargeKey: 48
        ]

        let registry: [String: Any] = [
            "ExternalConnected": true,
            "Voltage": 12_000,
            "InstantAmperage": 2_000,
            "DesignCapacity": 5_000,
            "AppleRawMaxCapacity": 4_600,
            "CycleCount": 142,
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
        XCTAssertEqual(status.netPowerWatts ?? 0, 24.0, accuracy: 0.001)
        XCTAssertEqual(status.formattedNetPower, "+24.0 W")
        XCTAssertEqual(status.timeToFullMinutes, 48)
        XCTAssertEqual(status.formattedTimeToFull, "48m")
        XCTAssertNil(status.timeToEmptyMinutes)
        XCTAssertEqual(status.healthPercentage, 92)
        XCTAssertEqual(status.formattedHealthPercentage, "92%")
        XCTAssertEqual(status.cycleCount, 142)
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

        // -1000 mA encoded as unsigned 64-bit integer (common on Apple Silicon IORegistry)
        let wrappedNegative = UInt64(bitPattern: Int64(-1_000))
        let registry: [String: Any] = [
            "ExternalConnected": false,
            "Voltage": 11_500,
            "Amperage": NSNumber(value: wrappedNegative)
        ]

        let status = IOKitBatteryService.parseStatus(from: description, registryProperties: registry)

        XCTAssertEqual(status.percentage, 84)
        XCTAssertEqual(status.formattedPercentage, "84%")
        XCTAssertEqual(status.chargingState, .discharging)
        XCTAssertEqual(status.powerSource, .battery)
        XCTAssertEqual(status.isChargerConnected, false)
        XCTAssertEqual(status.chargerStatusText, "Not Connected")
        XCTAssertEqual(status.amperageMilliamps, -1_000)
        XCTAssertEqual(status.netPowerWatts ?? 0, -11.5, accuracy: 0.001)
        XCTAssertEqual(status.formattedNetPower, "-11.5 W")
        XCTAssertEqual(status.timeToEmptyMinutes, 315)
        XCTAssertEqual(status.formattedTimeToEmpty, "5h 15m")
        XCTAssertNil(status.timeToFullMinutes)
        XCTAssertEqual(status.symbolName, "battery.75percent")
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
        XCTAssertNil(status.healthPercentage)
        XCTAssertEqual(status.formattedHealthPercentage, "Unavailable")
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
        XCTAssertEqual(status.cycleCount, 88)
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
        XCTAssertNil(status.healthPercentage)
        XCTAssertEqual(status.formattedHealthPercentage, "Unavailable")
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
            lastUpdated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let service = MockBatteryService(initialResult: .success(initial))

        let viewModel = BatteryMenuBarViewModel(service: service)

        XCTAssertEqual(viewModel.status, initial)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.menuBarPercentageText, "64%")
        XCTAssertEqual(viewModel.chargingStatusText, "On Battery")
        XCTAssertEqual(viewModel.powerSourceText, "Battery Power")
        XCTAssertEqual(viewModel.netPowerText, "-9.2 W")
        XCTAssertEqual(viewModel.timeToEmptyText, "4h 10m")
        XCTAssertEqual(viewModel.timeToFullText, "Unavailable")
        XCTAssertEqual(viewModel.chargerStatusText, "Not Connected")
        XCTAssertEqual(viewModel.healthPercentageText, "91%")
        XCTAssertEqual(viewModel.liveSamples.count, 1)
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
        let viewModel = BatteryMenuBarViewModel(service: service)

        service.nextResult = .failure(.batteryInfoUnavailable)
        viewModel.refresh()

        XCTAssertNil(viewModel.status)
        XCTAssertEqual(viewModel.menuBarPercentageText, "--")
        XCTAssertEqual(viewModel.chargingStatusText, "Unavailable")
        XCTAssertEqual(viewModel.netPowerText, "Unavailable")
        XCTAssertEqual(viewModel.healthPercentageText, "Unavailable")
        XCTAssertEqual(viewModel.chargerStatusText, "Unavailable")
        XCTAssertEqual(viewModel.errorMessage, BatteryServiceError.batteryInfoUnavailable.errorDescription)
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
        let viewModel = BatteryMenuBarViewModel(service: service)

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
        let viewModel = BatteryMenuBarViewModel(service: service)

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
        let viewModel = BatteryMenuBarViewModel(service: service, samplingInterval: 60)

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
