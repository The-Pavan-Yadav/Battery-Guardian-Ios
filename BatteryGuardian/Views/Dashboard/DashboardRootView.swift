import SwiftUI

struct DashboardRootView: View {
    @Bindable var viewModel: BatteryMenuBarViewModel
    @Namespace private var sidebarNamespace

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            Rectangle()
                .fill(DashboardTheme.divider)
                .frame(width: 1)

            detailContent
        }
        .background(DashboardTheme.background)
        .preferredColorScheme(.dark)
        .frame(minWidth: 900, minHeight: 620)
        .onAppear {
            viewModel.setDashboardVisible(true)
        }
        .onDisappear {
            viewModel.setDashboardVisible(false)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // App identity header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(DashboardTheme.accent.opacity(0.14))
                        .frame(width: 30, height: 30)

                    Image(systemName: "bolt.batteryblock.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DashboardTheme.accent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Battery Guardian")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DashboardTheme.textPrimary)

                    Text("macOS Monitor")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 22)

            // Navigation items
            VStack(spacing: 4) {
                ForEach(DashboardSection.allCases) { section in
                    sidebarRow(for: section)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Minimalist footer status
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DashboardTheme.accent)
                    Text("100% Offline")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DashboardTheme.textSecondary)
                }

                Text("Read-only telemetry")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .padding(16)
        }
        .frame(width: 212)
        .background(DashboardTheme.sidebarBackground)
    }

    private func sidebarRow(for section: DashboardSection) -> some View {
        let isSelected = viewModel.selectedSection == section

        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.selectedSection = section
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbolName)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? DashboardTheme.accent : DashboardTheme.textSecondary)
                    .frame(width: 20)

                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? DashboardTheme.textPrimary : DashboardTheme.textSecondary)

                Spacer()

                if !section.isImplemented {
                    Text("Soon")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DashboardTheme.cardBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "activeSidebarItem", in: sidebarNamespace)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var detailContent: some View {
        switch viewModel.selectedSection {
        case .overview:
            OverviewView(viewModel: viewModel)
        case .batteryHealth:
            BatteryHealthView(viewModel: viewModel)
        case .charging:
            ChargingView(viewModel: viewModel)
        case .analytics, .settings:
            PlaceholderSectionView(section: viewModel.selectedSection)
        }
    }
}
