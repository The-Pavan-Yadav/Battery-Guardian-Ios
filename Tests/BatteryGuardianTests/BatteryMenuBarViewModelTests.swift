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
            kIOPSPowerSourceStateKey: kIOPSACPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description, now: now)

        XCTAssertEqual(status.percentage, 76)
        XCTAssertEqual(status.formattedPercentage, "76%")
        XCTAssertEqual(status.chargingState, .charging)
        XCTAssertEqual(status.powerSource, .acPower)
        XCTAssertTrue(status.isBatteryPresent)
        XCTAssertEqual(status.symbolName, "battery.100percent.bolt")
        XCTAssertEqual(status.lastUpdated, now)
    }

    func testParseDischargingBatteryDescriptionScalesCapacity() {
        let description: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 4200,
            kIOPSMaxCapacityKey: 5000,
            kIOPSIsChargingKey: false,
            kIOPSIsChargedKey: false,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue
        ]

        let status = IOKitBatteryService.parseStatus(from: description)

        XCTAssertEqual(status.percentage, 84)
        XCTAssertEqual(status.formattedPercentage, "84%")
        XCTAssertEqual(status.chargingState, .discharging)
        XCTAssertEqual(status.powerSource, .battery)
        XCTAssertEqual(status.symbolName, "battery.75percent")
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
    func testViewModelLoadsInitialStatusAndStartsMonitoring() {
        let initial = BatteryStatus(
            percentage: 64,
            chargingState: .discharging,
            powerSource: .battery,
            isBatteryPresent: true,
            lastUpdated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let service = MockBatteryService(initialResult: .success(initial))

        let viewModel = BatteryMenuBarViewModel(service: service)

        XCTAssertEqual(viewModel.status, initial)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.menuBarPercentageText, "64%")
        XCTAssertEqual(viewModel.chargingStatusText, "On Battery")
        XCTAssertEqual(viewModel.powerSourceText, "Battery Power")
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
        XCTAssertEqual(viewModel.chargingStatusText, "Status Unavailable")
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
    }

    @MainActor
    func testViewModelStopMonitoringCallsService() {
        let service = MockBatteryService(initialResult: .failure(.batteryInfoUnavailable))
        let viewModel = BatteryMenuBarViewModel(service: service)

        viewModel.stopMonitoring()
        viewModel.stopMonitoring()

        XCTAssertEqual(service.stopMonitoringCallCount, 1)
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
