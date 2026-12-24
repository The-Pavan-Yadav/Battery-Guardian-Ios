import SwiftUI

struct MetricCardView: View {
    let title: String
    let value: String
    let subtitle: String
    let symbolName: String
    var valueColor: Color = DashboardTheme.textPrimary
    var iconColor: Color = DashboardTheme.accent

    private var isUnavailable: Bool {
        value == "Unavailable" || value == "--"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isUnavailable ? DashboardTheme.textTertiary : iconColor)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill((isUnavailable ? Color.white : iconColor).opacity(0.10))
                    )

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(value)
                    .font(.system(size: isUnavailable ? 18 : 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isUnavailable ? DashboardTheme.textTertiary : valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardCard(padding: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value). \(subtitle)")
    }
}
