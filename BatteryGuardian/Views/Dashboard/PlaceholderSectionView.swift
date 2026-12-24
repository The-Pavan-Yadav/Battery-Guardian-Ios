import SwiftUI

struct PlaceholderSectionView: View {
    let section: DashboardSection

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("Planned for a subsequent phase")
                    .font(.system(size: 12.5))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: section.symbolName)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(DashboardTheme.accent)
                        .frame(width: 42, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(DashboardTheme.accent.opacity(0.10))
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(section.title) Module")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DashboardTheme.textPrimary)
                        Text("Not implemented in this phase")
                            .font(.system(size: 12))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }

                Text(section.phaseDescription)
                    .font(.system(size: 13))
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !section.plannedItems.isEmpty {
                    Divider()
                        .overlay(DashboardTheme.divider)

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(section.plannedItems, id: \.self) { item in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(DashboardTheme.accent.opacity(0.65))
                                    .frame(width: 5, height: 5)
                                Text(item)
                                    .font(.system(size: 13))
                                    .foregroundStyle(DashboardTheme.textSecondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 540, alignment: .leading)
            .dashboardCard(padding: 24)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
        .background(DashboardTheme.background)
    }
}
