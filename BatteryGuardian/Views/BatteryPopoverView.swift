import AppKit
import SwiftUI

struct BatteryPopoverView: View {
    let viewModel: BatteryMenuBarViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if let errorMessage = viewModel.errorMessage {
                unavailableSection(message: errorMessage)
            } else if let status = viewModel.status {
                statusDetailsSection(status: status)
            }

            Divider()

            VStack(spacing: 4) {
                Button("Open Dashboard") {
                    openWindow(id: "dashboard")
                    NSApplication.shared.activate()
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3)
                .accessibilityHint("Opens the main Battery Guardian dashboard window")

                Button("Quit Battery Guardian") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3)
            }
        }
        .padding(14)
        .frame(width: 268)
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: viewModel.menuBarSymbolName)
                .font(.title2)
                .foregroundStyle(statusColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text("Battery Guardian")
                    .font(.headline)

                Text(viewModel.chargingStatusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 8)

            Text(viewModel.menuBarPercentageText)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(viewModel.accessibilitySummary)
    }

    @ViewBuilder
    private func statusDetailsSection(status: BatteryStatus) -> some View {
        if let percentage = status.percentage {
            ProgressView(value: Double(percentage), total: 100)
                .progressViewStyle(.linear)
                .tint(statusColor)
                .accessibilityHidden(true)
        }

        VStack(spacing: 6) {
            HStack {
                Text("Power Source")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.powerSourceText)
                    .foregroundStyle(.primary)
            }

            if status.netPowerWatts != nil {
                HStack {
                    Text("Net Power")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(viewModel.netPowerText)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
        }
        .font(.callout)
    }

    private func unavailableSection(message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusColor: Color {
        guard let status = viewModel.status else {
            return .secondary
        }

        switch status.chargingState {
        case .charging, .charged:
            return DashboardTheme.accent
        case .notCharging:
            return DashboardTheme.accent.opacity(0.85)
        case .discharging:
            if let percentage = status.percentage {
                if percentage <= 10 {
                    return DashboardTheme.critical
                }
                if percentage <= 20 {
                    return DashboardTheme.warning
                }
            }
            return .primary
        case .unknown:
            return .secondary
        }
    }
}
