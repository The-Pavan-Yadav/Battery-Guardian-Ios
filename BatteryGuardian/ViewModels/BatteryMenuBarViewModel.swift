import Foundation
import Observation

@MainActor
@Observable
final class BatteryMenuBarViewModel {
    nonisolated static let maxLiveSamples = 180
    nonisolated static let liveSamplingInterval: TimeInterval = 10

    var selectedSection: DashboardSection = .overview

    private(set) var status: BatteryStatus?
    private(set) var errorMessage: String?
    private(set) var liveSamples: [BatterySample] = []
    private(set) var isDashboardVisible = false

    private let service: BatteryMonitoring
    private let samplingInterval: TimeInterval
    private var isMonitoring = false
    private var samplingTimer: Timer?

    init(
        service: BatteryMonitoring = IOKitBatteryService(),
        samplingInterval: TimeInterval = BatteryMenuBarViewModel.liveSamplingInterval
    ) {
        self.service = service
        self.samplingInterval = samplingInterval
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
        status?.chargingState.displayText ?? "Unavailable"
    }

    var powerSourceText: String {
        status?.powerSource.displayText ?? "Unavailable"
    }

    var netPowerText: String {
        status?.formattedNetPower ?? "Unavailable"
    }

    var netPowerSubtitle: String {
        status?.netPowerSubtitle ?? "No battery sensor data"
    }

    var timeToEmptyText: String {
        status?.formattedTimeToEmpty ?? "Unavailable"
    }

    var timeToEmptySubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.timeToEmptyMinutes != nil {
            return "Estimated runtime left"
        }
        if status.chargingState == .discharging {
            return "Estimate not reported"
        }
        return "Available on battery"
    }

    var timeToFullText: String {
        status?.formattedTimeToFull ?? "Unavailable"
    }

    var timeToFullSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.timeToFullMinutes != nil {
            return "Estimated until full"
        }
        if status.chargingState == .charging {
            return "Estimate not reported"
        }
        if status.chargingState == .charged {
            return "Already fully charged"
        }
        return "Not currently charging"
    }

    var chargerStatusText: String {
        status?.chargerStatusText ?? "Unavailable"
    }

    var chargerSubtitle: String {
        status?.chargerSubtitle ?? "No battery sensor data"
    }

    var healthPercentageText: String {
        status?.formattedHealthPercentage ?? "Unavailable"
    }

    var healthSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.healthPercentage != nil {
            return "Full vs. design capacity"
        }
        return "Not reported by macOS"
    }

    var degradationPercentageText: String {
        status?.formattedDegradationPercentage ?? "Unavailable"
    }

    var degradationSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.degradationPercentage != nil {
            return "Capacity lost since new"
        }
        return "Comparable capacities unavailable"
    }

    var designCapacityText: String {
        status?.formattedDesignCapacity ?? "Unavailable"
    }

    var designCapacitySubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.designCapacityMAh != nil {
            return "Original factory rating"
        }
        return "Not reported by macOS"
    }

    var fullChargeCapacityText: String {
        status?.formattedFullChargeCapacity ?? "Unavailable"
    }

    var fullChargeCapacitySubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.fullChargeCapacityMAh != nil {
            return "Current usable maximum"
        }
        return "Not reported by macOS"
    }

    var capacityLossText: String {
        status?.formattedCapacityLoss ?? "Unavailable"
    }

    var cycleCountText: String {
        status?.formattedCycleCount ?? "Unavailable"
    }

    var cycleCountSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.cycleCount != nil {
            return "Completed charge cycles"
        }
        return "Not reported by macOS"
    }

    var batteryConditionText: String {
        status?.formattedCondition ?? "Unavailable"
    }

    var batteryConditionSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.batteryCondition != nil {
            return "Reported by macOS"
        }
        return "Not reported by macOS"
    }

    var temperatureText: String {
        status?.formattedTemperature ?? "Unavailable"
    }

    var temperatureSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.temperatureCelsius != nil {
            return "Internal battery sensor"
        }
        return "Sensor unavailable"
    }

    var adapterWattsText: String {
        status?.formattedAdapterWatts ?? "Unavailable"
    }

    var adapterWattsSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.isChargerConnected == false {
            return "No adapter connected"
        }
        if status.adapterWatts != nil {
            return "Adapter rated supply"
        }
        if status.isChargerConnected == true {
            return "Rating not reported"
        }
        return "Adapter state unknown"
    }

    var voltageText: String {
        status?.formattedVoltage ?? "Unavailable"
    }

    var voltageSubtitle: String {
        guard let status else { return "Battery unavailable" }
        if status.voltageMillivolts != nil {
            return "Measured pack voltage"
        }
        return "Sensor unavailable"
    }

    var amperageText: String {
        status?.formattedAmperage ?? "Unavailable"
    }

    var amperageSubtitle: String {
        status?.formattedAmperageSubtitle ?? "Sensor unavailable"
    }

    var powerFlowDirection: PowerFlowDirection {
        status?.powerFlowDirection ?? .unavailable
    }

    var powerSamples: [BatterySample] {
        liveSamples.filter { $0.netPowerWatts != nil }
    }

    var minPowerWatts: Double? {
        powerSamples.compactMap(\.netPowerWatts).min()
    }

    var maxPowerWatts: Double? {
        powerSamples.compactMap(\.netPowerWatts).max()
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

    var hasChartablePercentageData: Bool {
        liveSamples.contains { $0.percentage != nil }
    }

    var hasChartablePowerData: Bool {
        liveSamples.contains { $0.netPowerWatts != nil }
    }

    func refresh() {
        switch service.readBatteryStatus() {
        case .success(let latestStatus):
            status = latestStatus
            errorMessage = nil
            recordSample(from: latestStatus)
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
        stopSamplingTimer()
        service.stopMonitoring()
    }

    func setDashboardVisible(_ visible: Bool) {
        guard isDashboardVisible != visible else { return }
        isDashboardVisible = visible

        if visible {
            refresh()
            startSamplingTimer()
        } else {
            stopSamplingTimer()
        }
    }

    private func startSamplingTimer() {
        stopSamplingTimer()
        let timer = Timer(timeInterval: samplingInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        timer.tolerance = min(samplingInterval * 0.2, 2.0)
        RunLoop.main.add(timer, forMode: .default)
        samplingTimer = timer
    }

    private func stopSamplingTimer() {
        samplingTimer?.invalidate()
        samplingTimer = nil
    }

    private func recordSample(from status: BatteryStatus) {
        let shouldAppend: Bool
        if let last = liveSamples.last {
            let elapsed = status.lastUpdated.timeIntervalSince(last.timestamp)
            let percentageChanged = status.percentage != last.percentage
            let stateChanged = status.chargingState != last.chargingState
            let powerChanged: Bool
            switch (status.netPowerWatts, last.netPowerWatts) {
            case let (lhs?, rhs?):
                powerChanged = abs(lhs - rhs) >= 0.05
            case (nil, nil):
                powerChanged = false
            default:
                powerChanged = true
            }
            shouldAppend = percentageChanged || stateChanged || powerChanged || elapsed >= samplingInterval
        } else {
            shouldAppend = true
        }

        guard shouldAppend else { return }

        liveSamples.append(
            BatterySample(
                timestamp: status.lastUpdated,
                percentage: status.percentage,
                netPowerWatts: status.netPowerWatts,
                chargingState: status.chargingState
            )
        )

        if liveSamples.count > Self.maxLiveSamples {
            liveSamples.removeFirst(liveSamples.count - Self.maxLiveSamples)
        }
    }
}
