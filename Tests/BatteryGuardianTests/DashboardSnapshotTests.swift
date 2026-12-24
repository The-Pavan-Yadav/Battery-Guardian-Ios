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

        let historyStore = try SQLiteBatteryHistoryStore(fileURL: nil)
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
            let record = HistoricalBatteryRecord(
                id: nil,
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
            historyRecords.append(record)
            _ = try historyStore.insert(record).get()
        }

        let viewModel = BatteryMenuBarViewModel(
            service: SnapshotBatteryService(status: fixtureStatus),
            historyStore: historyStore,
            preferencesStore: SnapshotPreferencesStore(),
            loginItemService: SnapshotLoginItemService(),
            lifecycleObserver: SnapshotLifecycleObserver()
        )
        viewModel.stopMonitoring()
        viewModel.flushStorageForTesting()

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

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        for (section, filename, size) in specs {
            viewModel.selectedSection = section
            let rootView = DashboardRootView(viewModel: viewModel)
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark)

            let hostingView = NSHostingView(rootView: rootView)
            hostingView.frame = NSRect(origin: .zero, size: size)
            hostingView.appearance = NSAppearance(named: .darkAqua)
            hostingView.wantsLayer = true

            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.059, alpha: 1.0)
            window.contentView = hostingView
            window.orderBack(nil)

            // Let SwiftUI commit layout, onAppear async analytics reload, and Swift Charts rendering.
            for _ in 0..<4 {
                hostingView.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                viewModel.flushStorageForTesting()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            hostingView.layoutSubtreeIfNeeded()
            window.displayIfNeeded()

            let scale: CGFloat = 2.0
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(size.width * scale),
                pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else {
                window.close()
                XCTFail("Failed to allocate bitmap for \(filename)")
                continue
            }
            bitmap.size = size
            hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
            window.close()

            let detailVariance = countDistinctSampledColors(in: bitmap, minXFraction: 0.25, maxXFraction: 0.96)
            print("SNAPSHOT_DETAIL_COLORS \(filename)=\(detailVariance)")
            XCTAssertGreaterThan(
                detailVariance,
                15,
                "Detail pane appears blank or flat for \(filename) (distinct colors: \(detailVariance))"
            )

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

    private func countDistinctSampledColors(
        in bitmap: NSBitmapImageRep,
        minXFraction: CGFloat,
        maxXFraction: CGFloat
    ) -> Int {
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        guard width > 0, height > 0 else { return 0 }

        let startX = Int(CGFloat(width) * minXFraction)
        let endX = Int(CGFloat(width) * maxXFraction)
        let stepX = max(1, (endX - startX) / 48)
        let stepY = max(1, height / 48)

        var colors = Set<Int>()
        for y in stride(from: stepY, to: height - stepY, by: stepY) {
            for x in stride(from: startX, to: endX, by: stepX) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let r = Int((color.redComponent * 31.0).rounded())
                let g = Int((color.greenComponent * 31.0).rounded())
                let b = Int((color.blueComponent * 31.0).rounded())
                colors.insert((r << 10) | (g << 5) | b)
            }
        }
        return colors.count
    }
}
