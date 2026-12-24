import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import BatteryGuardian

private final class SnapshotBatteryService: BatteryMonitoring {
    let status: BatteryStatus
    init(status: BatteryStatus) { self.status = status }
    func readBatteryStatus() -> Result<BatteryStatus, BatteryServiceError> { .success(status) }
    func startMonitoring(onChange: @escaping @Sendable () -> Void) {}
    func stopMonitoring() {}
}

private final class SnapshotPreferencesStore: PreferencesStoring {
    var value: AppPreferences = .default
    func load() -> AppPreferences { value }
    func save(_ preferences: AppPreferences) { value = preferences }
}

private final class SnapshotLoginItemService: LoginItemManaging {
    var status: LoginItemStatus = .disabled
    func setEnabled(_ enabled: Bool) throws { status = enabled ? .enabled : .disabled }
}

private final class SnapshotLifecycleObserver: SystemPowerLifecycleObserving {
    func startObserving(onWillSleep: @escaping @Sendable () -> Void, onDidWake: @escaping @Sendable () -> Void) {}
    func stopObserving() {}
}

final class DashboardSnapshotTests: XCTestCase {
    @MainActor
    func testGenerateDashboardScreenshotsWhenEnabled() throws {
        guard ProcessInfo.processInfo.environment["GENERATE_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Set GENERATE_SCREENSHOTS=1 to render dashboard screenshots.")
        }

        let outputDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-screenshots", isDirectory: true)
        try? FileManager.default.removeItem(at: outputDir)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        print("SNAPSHOT_OUTPUT_DIR=\(outputDir.path)")

        let now = Date()
        let fixtureStatus = BatteryStatus(
            percentage: 76,
            chargingState: .charging,
            powerSource: .acPower,
            isBatteryPresent: true,
            isChargerConnected: true,
            netPowerWatts: 24.0,
            timeToEmptyMinutes: nil,
            timeToFullMinutes: 48,
            healthPercentage: 92,
            degradationPercentage: 8.0,
            adapterWatts: 67,
            voltageMillivolts: 12_140,
            amperageMilliamps: 1_977,
            designCapacityMAh: 5_000,
            fullChargeCapacityMAh: 4_600,
            cycleCount: 142,
            batteryCondition: "Normal",
            temperatureCelsius: 31.4,
            lastUpdated: now
        )

        let viewModel = BatteryMenuBarViewModel(
            service: SnapshotBatteryService(status: fixtureStatus),
            historyStore: nil,
            preferencesStore: SnapshotPreferencesStore(),
            loginItemService: SnapshotLoginItemService(),
            lifecycleObserver: SnapshotLifecycleObserver()
        )
        viewModel.stopMonitoring()

        // Test-only illustrative history solely for rendering the Analytics screenshot on headless CI.
        var liveSamples: [BatterySample] = []
        var historyRecords: [HistoricalBatteryRecord] = []

        for i in 0..<18 {
            let timestamp = now.addingTimeInterval(Double(i - 17) * 600)
            let isDischarging = i < 9
            let pct = isDischarging ? (82 - i * 2) : (60 + (i - 9) * 2)
            let watts = isDischarging ? (-10.5 - Double(i % 3) * 1.4) : (26.0 - Double(i - 9) * 0.9)
            let state: ChargingState = isDischarging ? .discharging : .charging
            let source: PowerSourceType = isDischarging ? .battery : .acPower

            liveSamples.append(BatterySample(timestamp: timestamp, percentage: pct, netPowerWatts: watts, chargingState: state))
            historyRecords.append(
                HistoricalBatteryRecord(
                    id: Int64(i + 1),
                    timestamp: timestamp,
                    eventType: .sample,
                    percentage: pct,
                    chargingState: state,
                    powerSource: source,
                    isChargerConnected: !isDischarging,
                    netPowerWatts: watts,
                    voltageMillivolts: isDischarging ? 11_580 : 12_140,
                    amperageMilliamps: Int64((watts / 12.0) * 1000.0),
                    healthPercentage: 92,
                    degradationPercentage: 8.0,
                    designCapacityMAh: 5_000,
                    fullChargeCapacityMAh: 4_600,
                    cycleCount: 142,
                    temperatureCelsius: 31.4,
                    batteryCondition: "Normal"
                )
            )
        }

        let summary = BatteryAnalyticsCalculator.summarize(
            records: historyRecords,
            range: .twentyFourHours,
            expectedSamplingInterval: 600
        )

        viewModel.applySnapshotStateForTesting(
            status: fixtureStatus,
            liveSamples: liveSamples,
            analyticsSummary: summary,
            totalStoredRecords: historyRecords.count,
            databaseSizeBytes: 24_576
        )

        let specs: [(DashboardSection, String, CGSize)] = [
            (.overview, "01-overview.png", CGSize(width: 1080, height: 740)),
            (.batteryHealth, "02-battery-health.png", CGSize(width: 1080, height: 780)),
            (.analytics, "03-analytics.png", CGSize(width: 1080, height: 1120)),
            (.charging, "04-charging.png", CGSize(width: 1080, height: 760)),
            (.settings, "05-settings.png", CGSize(width: 1080, height: 920))
        ]

        for (section, filename, size) in specs {
            viewModel.selectedSection = section
            let rootView = DashboardRootView(viewModel: viewModel)
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark)

            let renderer = ImageRenderer(content: rootView)
            renderer.scale = 2.0
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)

            guard let cgImage = renderer.cgImage else {
                XCTFail("ImageRenderer returned nil CGImage for \(filename)")
                continue
            }

            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
                XCTFail("Failed to encode PNG for \(filename)")
                continue
            }

            let fileURL = outputDir.appendingPathComponent(filename)
            try pngData.write(to: fileURL, options: .atomic)
            let attachment = XCTAttachment(data: pngData, uniformTypeIdentifier: UTType.png.identifier)
            attachment.name = filename
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertGreaterThan(pngData.count, 10_000, "Screenshot \(filename) is unexpectedly small")
        }
    }
}
