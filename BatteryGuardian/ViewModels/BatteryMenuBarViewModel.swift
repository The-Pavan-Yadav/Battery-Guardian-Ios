import Foundation
import Observation

@MainActor
@Observable
final class BatteryMenuBarViewModel {
    nonisolated static let maxLiveSamples = 180
    nonisolated static let liveSamplingInterval: TimeInterval = 10
    nonisolated static let retentionCheckInterval: TimeInterval = 3_600

    var selectedSection: DashboardSection = .overview

    var analyticsRange: AnalyticsTimeRange = .twentyFourHours {
        didSet {
            if analyticsRange != oldValue {
                reloadAnalytics()
            }
        }
    }

    private(set) var preferences: AppPreferences
    private(set) var loginItemStatus: LoginItemStatus = .disabled
    private(set) var loginItemErrorMessage: String?

    private(set) var status: BatteryStatus?
    private(set) var errorMessage: String?
    private(set) var storageErrorMessage: String?
    private(set) var liveSamples: [BatterySample] = []
    private(set) var analyticsSummary: BatteryAnalyticsSummary
    private(set) var totalStoredRecords: Int = 0
    private(set) var databaseSizeBytes: Int64?
    private(set) var isDashboardVisible = false

    private let service: BatteryMonitoring
    private let historyStore: BatteryHistoryStoring?
    private let preferencesStore: PreferencesStoring
    private let loginItemService: LoginItemManaging
    private let lifecycleObserver: SystemPowerLifecycleObserving
    private let customSamplingInterval: TimeInterval?

    private var isMonitoring = false
    private var isSystemAsleep = false
    private var samplingTimer: Timer?
    private var historyTimer: Timer?
    private var lastHistoricalSaveDate: Date?
    private var lastRetentionCheckDate: Date?

    init(
        service: BatteryMonitoring = IOKitBatteryService(),
        historyStore: BatteryHistoryStoring? = try? SQLiteBatteryHistoryStore(),
        preferencesStore: PreferencesStoring = UserDefaultsPreferencesStore(),
        loginItemService: LoginItemManaging = SMAppServiceLoginItemService(),
        lifecycleObserver: SystemPowerLifecycleObserving = WorkspacePowerLifecycleObserver(),
        samplingInterval: TimeInterval? = nil
    ) {
        self.service = service
        self.historyStore = historyStore
        self.preferencesStore = preferencesStore
        self.loginItemService = loginItemService
        self.lifecycleObserver = lifecycleObserver
        self.customSamplingInterval = samplingInterval

        let loadedPreferences = preferencesStore.load()
        self.preferences = loadedPreferences
        self.loginItemStatus = loginItemService.status
        self.analyticsSummary = BatteryAnalyticsCalculator.summarize(
            records: [],
            range: .twentyFourHours,
            expectedSamplingInterval: loadedPreferences.historySamplingInterval.seconds
        )

        pruneExpiredHistoryIfNeeded(force: true)
        refresh(recordEvent: .sample)
        reloadAnalytics()
        startMonitoring()
    }

    // MARK: - Menu Bar Display

    var menuBarDisplayMode: MenuBarDisplayMode {
        preferences.menuBarDisplayMode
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
        preferences.temperatureUnit.format(celsius: status?.temperatureCelsius)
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

    // MARK: - App Metadata

    var appVersionText: String {
        let value = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        guard let value, !value.isEmpty else { return "Unavailable" }
        return value
    }

    var appBuildText: String {
        let value = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        guard let value, !value.isEmpty else { return "Unavailable" }
        return value
    }

    var formattedDatabaseSize: String {
        guard let databaseSizeBytes else { return "Unavailable" }
        return ByteCountFormatter.string(fromByteCount: databaseSizeBytes, countStyle: .file)
    }

    var isLaunchAtLoginEnabled: Bool {
        loginItemStatus == .enabled
    }

    var activeRefreshInterval: TimeInterval {
        customSamplingInterval ?? preferences.refreshInterval.seconds
    }

    // MARK: - Actions & Lifecycle

    func refresh() {
        refresh(recordEvent: nil)
    }

    func refresh(recordEvent explicitEvent: BatteryRecordEventType?) {
        let previousStatus = status

        switch service.readBatteryStatus() {
        case .success(let latestStatus):
            status = latestStatus
            errorMessage = nil
            recordLiveSample(from: latestStatus)
            persistIfNeeded(latestStatus: latestStatus, previousStatus: previousStatus, explicitEvent: explicitEvent)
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
                self?.refresh(recordEvent: .powerStateChange)
            }
        }

        lifecycleObserver.startObserving(
            onWillSleep: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleWillSleep()
                }
            },
            onDidWake: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleDidWake()
                }
            }
        )

        startHistoryTimer()
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        stopSamplingTimer()
        stopHistoryTimer()
        lifecycleObserver.stopObserving()
        service.stopMonitoring()
    }

    func setDashboardVisible(_ visible: Bool) {
        guard isDashboardVisible != visible else { return }
        isDashboardVisible = visible

        if visible {
            refresh(recordEvent: nil)
            reloadAnalytics()
            if !isSystemAsleep {
                startSamplingTimer()
            }
        } else {
            stopSamplingTimer()
        }
    }

    func reloadAnalytics() {
        guard let historyStore else {
            analyticsSummary = BatteryAnalyticsCalculator.summarize(
                records: [],
                range: analyticsRange,
                expectedSamplingInterval: preferences.historySamplingInterval.seconds
            )
            totalStoredRecords = 0
            databaseSizeBytes = nil
            return
        }

        let startDate = analyticsRange.startDate()
        switch historyStore.fetchRecords(from: startDate, to: nil) {
        case .success(let records):
            analyticsSummary = BatteryAnalyticsCalculator.summarize(
                records: records,
                range: analyticsRange,
                expectedSamplingInterval: preferences.historySamplingInterval.seconds
            )
            storageErrorMessage = nil
        case .failure(let error):
            storageErrorMessage = error.errorDescription
        }

        updateStorageMetrics()
    }

    // MARK: - Preferences Management

    func setMenuBarDisplayMode(_ mode: MenuBarDisplayMode) {
        preferences.menuBarDisplayMode = mode
        preferencesStore.save(preferences)
    }

    func setTemperatureUnit(_ unit: TemperatureUnit) {
        preferences.temperatureUnit = unit
        preferencesStore.save(preferences)
    }

    func setRefreshInterval(_ interval: RefreshInterval) {
        preferences.refreshInterval = interval
        preferencesStore.save(preferences)
        if isDashboardVisible && !isSystemAsleep {
            startSamplingTimer()
        }
    }

    func setHistorySamplingInterval(_ interval: HistorySamplingInterval) {
        preferences.historySamplingInterval = interval
        preferencesStore.save(preferences)
        if isMonitoring && !isSystemAsleep {
            startHistoryTimer()
        }
        reloadAnalytics()
    }

    func setRetentionPeriod(_ period: RetentionPeriod) {
        preferences.retentionPeriod = period
        preferencesStore.save(preferences)
        pruneExpiredHistoryIfNeeded(force: true)
        reloadAnalytics()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemErrorMessage = nil
        do {
            try loginItemService.setEnabled(enabled)
            loginItemStatus = loginItemService.status
        } catch {
            loginItemStatus = loginItemService.status
            loginItemErrorMessage = "Unable to update Launch at Login: \(error.localizedDescription)"
        }
    }

    func refreshLoginItemStatus() {
        loginItemStatus = loginItemService.status
    }

    func restoreDefaultPreferences() {
        preferences = .default
        preferencesStore.save(preferences)
        if isDashboardVisible && !isSystemAsleep {
            startSamplingTimer()
        }
        if isMonitoring && !isSystemAsleep {
            startHistoryTimer()
        }
        pruneExpiredHistoryIfNeeded(force: true)
        reloadAnalytics()
    }

    func clearHistory() -> Result<Void, BatteryStorageError> {
        guard let historyStore else {
            return .success(())
        }
        switch historyStore.clearAllRecords() {
        case .success:
            lastHistoricalSaveDate = nil
            storageErrorMessage = nil
            reloadAnalytics()
            return .success(())
        case .failure(let error):
            storageErrorMessage = error.errorDescription
            return .failure(error)
        }
    }

    func exportHistoryCSV() -> Result<(csv: String, count: Int), BatteryStorageError> {
        guard let historyStore else {
            return .success((csv: BatteryCSVExporter.export(records: [], temperatureUnit: preferences.temperatureUnit), count: 0))
        }
        switch historyStore.fetchRecords(from: nil, to: nil) {
        case .success(let records):
            let csv = BatteryCSVExporter.export(records: records, temperatureUnit: preferences.temperatureUnit)
            return .success((csv: csv, count: records.count))
        case .failure(let error):
            storageErrorMessage = error.errorDescription
            return .failure(error)
        }
    }

    // MARK: - Private Helpers

    private func handleWillSleep() {
        isSystemAsleep = true
        stopSamplingTimer()
        stopHistoryTimer()
        refresh(recordEvent: .sleep)
    }

    private func handleDidWake() {
        isSystemAsleep = false
        refresh(recordEvent: .wake)
        startHistoryTimer()
        if isDashboardVisible {
            startSamplingTimer()
            reloadAnalytics()
        }
    }

    private func startSamplingTimer() {
        stopSamplingTimer()
        let interval = activeRefreshInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh(recordEvent: nil)
            }
        }
        timer.tolerance = min(interval * 0.2, 2.0)
        RunLoop.main.add(timer, forMode: .default)
        samplingTimer = timer
    }

    private func stopSamplingTimer() {
        samplingTimer?.invalidate()
        samplingTimer = nil
    }

    private func startHistoryTimer() {
        stopHistoryTimer()
        let interval = preferences.historySamplingInterval.seconds
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh(recordEvent: .sample)
            }
        }
        timer.tolerance = min(interval * 0.1, 30.0)
        RunLoop.main.add(timer, forMode: .default)
        historyTimer = timer
    }

    private func stopHistoryTimer() {
        historyTimer?.invalidate()
        historyTimer = nil
    }

    private func persistIfNeeded(
        latestStatus: BatteryStatus,
        previousStatus: BatteryStatus?,
        explicitEvent: BatteryRecordEventType?
    ) {
        guard let historyStore else { return }

        let stateChanged: Bool
        if let previousStatus {
            stateChanged = latestStatus.chargingState != previousStatus.chargingState
                || latestStatus.powerSource != previousStatus.powerSource
                || latestStatus.isChargerConnected != previousStatus.isChargerConnected
        } else {
            stateChanged = false
        }

        let eventToStore: BatteryRecordEventType?
        if explicitEvent == .sleep || explicitEvent == .wake {
            eventToStore = explicitEvent
        } else if explicitEvent == .powerStateChange && stateChanged {
            eventToStore = .powerStateChange
        } else if explicitEvent == .sample {
            eventToStore = .sample
        } else if stateChanged {
            eventToStore = .powerStateChange
        } else if let lastSave = lastHistoricalSaveDate {
            let elapsed = latestStatus.lastUpdated.timeIntervalSince(lastSave)
            eventToStore = elapsed >= preferences.historySamplingInterval.seconds ? .sample : nil
        } else {
            eventToStore = .sample
        }

        guard let eventToStore else { return }

        let record = HistoricalBatteryRecord(status: latestStatus, eventType: eventToStore)
        switch historyStore.insert(record) {
        case .success(let inserted):
            if inserted {
                lastHistoricalSaveDate = latestStatus.lastUpdated
                pruneExpiredHistoryIfNeeded(force: false)
                if isDashboardVisible && (selectedSection == .analytics || selectedSection == .settings) {
                    reloadAnalytics()
                } else {
                    updateStorageMetrics()
                }
            }
        case .failure(let error):
            storageErrorMessage = error.errorDescription
        }
    }

    private func pruneExpiredHistoryIfNeeded(force: Bool) {
        guard let historyStore else { return }
        let now = Date()
        if !force, let lastCheck = lastRetentionCheckDate, now.timeIntervalSince(lastCheck) < Self.retentionCheckInterval {
            return
        }
        lastRetentionCheckDate = now
        let cutoff = preferences.retentionPeriod.cutoffDate(relativeTo: now)
        if case .failure(let error) = historyStore.pruneRecords(olderThan: cutoff) {
            storageErrorMessage = error.errorDescription
        }
    }

    private func updateStorageMetrics() {
        guard let historyStore else {
            totalStoredRecords = 0
            databaseSizeBytes = nil
            return
        }
        if case .success(let count) = historyStore.recordCount() {
            totalStoredRecords = count
        }
        databaseSizeBytes = historyStore.databaseSizeBytes()
    }

    private func recordLiveSample(from status: BatteryStatus) {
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
            shouldAppend = percentageChanged || stateChanged || powerChanged || elapsed >= activeRefreshInterval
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
