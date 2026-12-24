import Foundation
import Observation

@MainActor
@Observable
final class BatteryMenuBarViewModel {
    nonisolated static let maxLiveSamples = 180
    nonisolated static let liveSamplingInterval: TimeInterval = 10
    nonisolated static let retentionCheckInterval: TimeInterval = 3_600
    nonisolated static let freshReadingReuseWindow: TimeInterval = 2.0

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
    private(set) var isLoadingAnalytics = false

    private let service: BatteryMonitoring
    private let historyStore: BatteryHistoryStoring?
    private let preferencesStore: PreferencesStoring
    private let loginItemService: LoginItemManaging
    private let lifecycleObserver: SystemPowerLifecycleObserving
    private let customSamplingInterval: TimeInterval?
    private let storageQueue = DispatchQueue(label: "com.batteryguardian.storage", qos: .utility)

    private var isMonitoring = false
    private var isSystemAsleep = false
    private var samplingTimer: Timer?
    private var historyTimer: Timer?
    private var lastRefreshDate: Date?
    private var lastHistoricalSaveDate: Date?
    private var lastRetentionCheckDate: Date?
    private var analyticsRequestID = 0
    private var hasLoadedAnalyticsOnce = false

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
            lastRefreshDate = Date()
            recordLiveSample(from: latestStatus)
            persistIfNeeded(latestStatus: latestStatus, previousStatus: previousStatus, explicitEvent: explicitEvent)
        case .failure(let error):
            status = nil
            errorMessage = error.errorDescription
            lastRefreshDate = Date()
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
            // Avoid a redundant immediate IOKit read when a fresh reading was just taken.
            if let lastRefreshDate, Date().timeIntervalSince(lastRefreshDate) < 1.0 {
                if !hasLoadedAnalyticsOnce {
                    reloadAnalytics()
                }
            } else {
                refresh(recordEvent: nil)
                reloadAnalytics()
            }
            if !isSystemAsleep {
                startSamplingTimer()
            }
        } else {
            stopSamplingTimer()
        }
    }

    /// Loads historical records and computes analytics entirely off the main thread.
    /// Supersedes older in-flight requests when the user switches time ranges rapidly.
    func reloadAnalytics() {
        guard let historyStore else {
            analyticsSummary = BatteryAnalyticsCalculator.summarize(
                records: [],
                range: analyticsRange,
                expectedSamplingInterval: preferences.historySamplingInterval.seconds
            )
            totalStoredRecords = 0
            databaseSizeBytes = nil
            isLoadingAnalytics = false
            hasLoadedAnalyticsOnce = true
            return
        }

        analyticsRequestID += 1
        let requestID = analyticsRequestID
        let range = analyticsRange
        let startDate = range.startDate()
        let samplingInterval = preferences.historySamplingInterval.seconds
        isLoadingAnalytics = true

        storageQueue.async { [weak self] in
            let fetchResult = historyStore.fetchRecords(from: startDate, to: nil)
            let countResult = historyStore.recordCount()
            let sizeBytes = historyStore.databaseSizeBytes()

            let computedSummary: BatteryAnalyticsSummary?
            let fetchError: String?
            switch fetchResult {
            case .success(let records):
                computedSummary = BatteryAnalyticsCalculator.summarize(
                    records: records,
                    range: range,
                    expectedSamplingInterval: samplingInterval
                )
                fetchError = nil
            case .failure(let error):
                computedSummary = nil
                fetchError = error.errorDescription
            }

            let countValue: Int?
            if case .success(let count) = countResult {
                countValue = count
            } else {
                countValue = nil
            }

            Task { @MainActor [weak self] in
                guard let self, requestID == self.analyticsRequestID else { return }
                self.isLoadingAnalytics = false
                self.hasLoadedAnalyticsOnce = true
                if let computedSummary {
                    self.analyticsSummary = computedSummary
                }
                if let countValue {
                    self.totalStoredRecords = countValue
                }
                self.databaseSizeBytes = sizeBytes
                self.storageErrorMessage = fetchError
            }
        }
    }

    /// Synchronous helper strictly for deterministic unit tests.
    func flushStorageForTesting() {
        storageQueue.sync {}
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

    func clearHistoryAsync() async -> Result<Void, BatteryStorageError> {
        guard let historyStore else {
            return .success(())
        }
        let result: Result<Void, BatteryStorageError> = await withCheckedContinuation { continuation in
            storageQueue.async {
                continuation.resume(returning: historyStore.clearAllRecords())
            }
        }
        switch result {
        case .success:
            lastHistoricalSaveDate = nil
            storageErrorMessage = nil
            reloadAnalytics()
        case .failure(let error):
            storageErrorMessage = error.errorDescription
        }
        return result
    }

    func exportHistoryCSVAsync() async -> Result<(csv: String, count: Int), BatteryStorageError> {
        guard let historyStore else {
            return .success((csv: BatteryCSVExporter.export(records: [], temperatureUnit: preferences.temperatureUnit), count: 0))
        }
        let unit = preferences.temperatureUnit
        let result: Result<(csv: String, count: Int), BatteryStorageError> = await withCheckedContinuation { continuation in
            storageQueue.async {
                switch historyStore.fetchRecords(from: nil, to: nil) {
                case .success(let records):
                    let csv = BatteryCSVExporter.export(records: records, temperatureUnit: unit)
                    continuation.resume(returning: .success((csv: csv, count: records.count)))
                case .failure(let error):
                    continuation.resume(returning: .failure(error))
                }
            }
        }
        if case .failure(let error) = result {
            storageErrorMessage = error.errorDescription
        }
        return result
    }

    /// Loads deterministic test fixtures into the analytics view (used strictly by CI snapshot tests).
    func applySnapshotStateForTesting(
        status: BatteryStatus?,
        liveSamples: [BatterySample],
        analyticsSummary: BatteryAnalyticsSummary,
        totalStoredRecords: Int,
        databaseSizeBytes: Int64?
    ) {
        self.status = status
        self.errorMessage = nil
        self.storageErrorMessage = nil
        self.liveSamples = liveSamples
        self.analyticsSummary = analyticsSummary
        self.totalStoredRecords = totalStoredRecords
        self.databaseSizeBytes = databaseSizeBytes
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
                guard let self else { return }
                // Reuse the fresh reading if the live dashboard timer already queried IOKit recently.
                if let lastRefreshDate = self.lastRefreshDate,
                   let currentStatus = self.status,
                   Date().timeIntervalSince(lastRefreshDate) < Self.freshReadingReuseWindow {
                    self.persistIfNeeded(latestStatus: currentStatus, previousStatus: currentStatus, explicitEvent: .sample)
                } else {
                    self.refresh(recordEvent: .sample)
                }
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
        let retentionCutoff: Date?
        let now = Date()
        if let lastCheck = lastRetentionCheckDate, now.timeIntervalSince(lastCheck) < Self.retentionCheckInterval {
            retentionCutoff = nil
        } else {
            lastRetentionCheckDate = now
            retentionCutoff = preferences.retentionPeriod.cutoffDate(relativeTo: now)
        }

        storageQueue.async { [weak self] in
            let insertResult = historyStore.insert(record)
            var pruneError: String?
            if let retentionCutoff, case .failure(let error) = historyStore.pruneRecords(olderThan: retentionCutoff) {
                pruneError = error.errorDescription
            }

            let countValue: Int?
            if case .success(let count) = historyStore.recordCount() {
                countValue = count
            } else {
                countValue = nil
            }
            let sizeBytes = historyStore.databaseSizeBytes()

            Task { @MainActor [weak self] in
                guard let self else { return }
                switch insertResult {
                case .success(let inserted):
                    if inserted {
                        self.lastHistoricalSaveDate = latestStatus.lastUpdated
                        if self.isDashboardVisible && self.selectedSection == .analytics {
                            self.reloadAnalytics()
                        }
                    }
                    self.storageErrorMessage = pruneError
                case .failure(let error):
                    self.storageErrorMessage = error.errorDescription
                }
                if let countValue {
                    self.totalStoredRecords = countValue
                }
                self.databaseSizeBytes = sizeBytes
            }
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
        storageQueue.async { [weak self] in
            if case .failure(let error) = historyStore.pruneRecords(olderThan: cutoff) {
                Task { @MainActor [weak self] in
                    self?.storageErrorMessage = error.errorDescription
                }
            }
        }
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
