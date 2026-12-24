import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let viewModel: BatteryMenuBarViewModel

    @State private var showClearHistoryConfirmation = false
    @State private var showRestoreDefaultsConfirmation = false
    @State private var actionFeedbackMessage: String?
    @State private var actionFeedbackIsError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let actionFeedbackMessage {
                    feedbackBanner(message: actionFeedbackMessage, isError: actionFeedbackIsError)
                }

                generalSection
                samplingSection
                storageSection
                aboutSection
            }
            .padding(24)
        }
        .background(DashboardTheme.background)
        .onAppear {
            viewModel.refreshLoginItemStatus()
            viewModel.reloadAnalytics()
        }
        .confirmationDialog(
            "Clear Battery History?",
            isPresented: $showClearHistoryConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear \(viewModel.totalStoredRecords) Record\(viewModel.totalStoredRecords == 1 ? "" : "s")", role: .destructive) {
                Task {
                    switch await viewModel.clearHistoryAsync() {
                    case .success:
                        showFeedback("Local battery history cleared.", isError: false)
                    case .failure(let error):
                        showFeedback(error.errorDescription ?? "Failed to clear history.", isError: true)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all locally stored battery records. Your preferences will not be changed.")
        }
        .confirmationDialog(
            "Restore Default Preferences?",
            isPresented: $showRestoreDefaultsConfirmation,
            titleVisibility: .visible
        ) {
            Button("Restore Defaults", role: .destructive) {
                viewModel.restoreDefaultPreferences()
                showFeedback("Preferences restored to defaults.", isError: false)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Display mode, temperature unit, refresh interval, sampling interval, and retention period will reset to defaults. Stored history is preserved.")
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Settings")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("Preferences are stored locally on this Mac")
                    .font(.system(size: 12))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(DashboardTheme.accent)
                    .frame(width: 6, height: 6)
                Text("Offline · Read-Only")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(DashboardTheme.cardBackground)
                    .overlay(
                        Capsule()
                            .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                    )
            )
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("General & Display", symbolName: "slider.horizontal.3")

            VStack(spacing: 0) {
                settingsRow(
                    title: "Launch at Login",
                    subtitle: launchAtLoginSubtitle
                ) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { viewModel.isLaunchAtLoginEnabled },
                            set: { newValue in
                                viewModel.setLaunchAtLogin(newValue)
                                if let error = viewModel.loginItemErrorMessage {
                                    showFeedback(error, isError: true)
                                }
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .tint(DashboardTheme.accent)
                    .labelsHidden()
                    .disabled(viewModel.loginItemStatus == .unavailable)
                }

                rowDivider

                settingsRow(
                    title: "Menu Bar Display",
                    subtitle: "Choose what appears in the macOS menu bar"
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { viewModel.preferences.menuBarDisplayMode },
                            set: { viewModel.setMenuBarDisplayMode($0) }
                        )
                    ) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 190)
                }

                rowDivider

                settingsRow(
                    title: "Temperature Unit",
                    subtitle: "Applies to Battery Health and CSV exports"
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { viewModel.preferences.temperatureUnit },
                            set: { viewModel.setTemperatureUnit($0) }
                        )
                    ) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.symbol).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 110)
                }
            }
        }
        .dashboardCard(padding: 18)
    }

    private var samplingSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Telemetry & Sampling", symbolName: "waveform.path")

            VStack(spacing: 0) {
                settingsRow(
                    title: "Dashboard Refresh Interval",
                    subtitle: "Used only while the dashboard window is open"
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { viewModel.preferences.refreshInterval },
                            set: { viewModel.setRefreshInterval($0) }
                        )
                    ) {
                        ForEach(RefreshInterval.allCases) { interval in
                            Text(interval.displayName).tag(interval)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 165)
                }

                rowDivider

                settingsRow(
                    title: "Historical Sampling Interval",
                    subtitle: "Low-frequency background recording for Analytics"
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { viewModel.preferences.historySamplingInterval },
                            set: { viewModel.setHistorySamplingInterval($0) }
                        )
                    ) {
                        ForEach(HistorySamplingInterval.allCases) { interval in
                            Text(interval.displayName).tag(interval)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 165)
                }

                rowDivider

                settingsRow(
                    title: "History Retention",
                    subtitle: "Older records are pruned automatically"
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { viewModel.preferences.retentionPeriod },
                            set: { viewModel.setRetentionPeriod($0) }
                        )
                    ) {
                        ForEach(RetentionPeriod.allCases) { period in
                            Text(period.displayName).tag(period)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 165)
                }
            }
        }
        .dashboardCard(padding: 18)
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Data & Preferences", symbolName: "externaldrive")

            VStack(spacing: 0) {
                settingsRow(
                    title: "Local SQLite Storage",
                    subtitle: "Database size: \(viewModel.formattedDatabaseSize)"
                ) {
                    Text("\(viewModel.totalStoredRecords) record\(viewModel.totalStoredRecords == 1 ? "" : "s")")
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(DashboardTheme.textSecondary)
                }

                rowDivider

                settingsRow(
                    title: "Export History as CSV",
                    subtitle: "Save recorded telemetry to a local file"
                ) {
                    Button {
                        exportCSV()
                    } label: {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                rowDivider

                settingsRow(
                    title: "Clear Battery History",
                    subtitle: "Permanently remove all stored SQLite records"
                ) {
                    Button(role: .destructive) {
                        showClearHistoryConfirmation = true
                    } label: {
                        Label("Clear History", systemImage: "trash")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.totalStoredRecords == 0)
                }

                rowDivider

                settingsRow(
                    title: "Restore Default Preferences",
                    subtitle: "Reset display, unit, sampling, and retention settings"
                ) {
                    Button {
                        showRestoreDefaultsConfirmation = true
                    } label: {
                        Label("Restore Defaults", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .dashboardCard(padding: 18)
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("About Battery Guardian", symbolName: "info.circle")

            VStack(spacing: 0) {
                aboutRow(label: "Application", value: "Battery Guardian (macOS)")
                rowDivider
                aboutRow(label: "Version", value: "\(viewModel.appVersionText) (Build \(viewModel.appBuildText))")
                rowDivider
                aboutRow(label: "Developer", value: "Pavan Yadav")
                rowDivider
                aboutRow(label: "Architecture", value: "Offline · Read-Only · Local SQLite")
                rowDivider
                aboutRow(label: "Privacy", value: "No internet, notifications, ads, or charging controls")
            }
        }
        .dashboardCard(padding: 18)
    }

    private var launchAtLoginSubtitle: String {
        switch viewModel.loginItemStatus {
        case .enabled:
            return "Battery Guardian opens automatically at login"
        case .disabled:
            return "Start quietly in the menu bar when you log in"
        case .requiresApproval:
            return "Approval required in System Settings → Login Items"
        case .unavailable:
            return "Unavailable for this build location"
        }
    }

    private func sectionTitle(_ title: String, symbolName: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DashboardTheme.accent)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DashboardTheme.textPrimary)
        }
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            Spacer(minLength: 16)

            control()
        }
        .padding(.vertical, 10)
    }

    private func aboutRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(DashboardTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(DashboardTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 9)
    }

    private var rowDivider: some View {
        Divider()
            .overlay(DashboardTheme.divider)
    }

    private func feedbackBanner(message: String, isError: Bool) -> some View {
        let color = isError ? DashboardTheme.warning : DashboardTheme.accent
        return HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(color)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(DashboardTheme.textSecondary)
            Spacer()
            Button {
                actionFeedbackMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(color.opacity(0.22), lineWidth: 1)
                )
        )
    }

    private func exportCSV() {
        Task {
            switch await viewModel.exportHistoryCSVAsync() {
            case .failure(let error):
                showFeedback(error.errorDescription ?? "Unable to prepare CSV export.", isError: true)
            case .success(let payload):
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.commaSeparatedText]
                panel.canCreateDirectories = true
                panel.nameFieldStringValue = "battery-guardian-history.csv"
                panel.title = "Export Battery History"

                guard panel.runModal() == .OK, let url = panel.url else {
                    return
                }

                do {
                    try payload.csv.write(to: url, atomically: true, encoding: .utf8)
                    showFeedback("Exported \(payload.count) record\(payload.count == 1 ? "" : "s") to \(url.lastPathComponent).", isError: false)
                } catch {
                    showFeedback("Unable to save CSV file: \(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    private func showFeedback(_ message: String, isError: Bool) {
        actionFeedbackMessage = message
        actionFeedbackIsError = isError
    }
}
