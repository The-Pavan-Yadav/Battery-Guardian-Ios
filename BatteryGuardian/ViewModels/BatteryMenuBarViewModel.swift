import Foundation
import Observation

@MainActor
@Observable
final class BatteryMenuBarViewModel {
    private(set) var status: BatteryStatus?
    private(set) var errorMessage: String?

    private let service: BatteryMonitoring
    private var isMonitoring = false

    init(service: BatteryMonitoring = IOKitBatteryService()) {
        self.service = service
        refresh()
        startMonitoring()
    }

    var menuBarPercentageText: String {
        status?.formattedPercentage ?? "--"
    }

    var menuBarSymbolName: String {
        status?.symbolName ?? "battery.0percent"
    }

    var chargingStatusText: String {
        status?.chargingState.displayText ?? "Status Unavailable"
    }

    var powerSourceText: String {
        status?.powerSource.displayText ?? "Unknown"
    }

    var accessibilitySummary: String {
        guard let status else {
            return "Battery status unavailable"
        }
        if let percentage = status.percentage {
            return "Battery \(percentage) percent, \(status.chargingState.displayText)"
        }
        return "Battery percentage unavailable, \(status.chargingState.displayText)"
    }

    func refresh() {
        switch service.readBatteryStatus() {
        case .success(let latestStatus):
            status = latestStatus
            errorMessage = nil
        case .failure(let error):
            status = nil
            errorMessage = error.errorDescription
        }
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        service.startMonitoring { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        service.stopMonitoring()
    }
}
