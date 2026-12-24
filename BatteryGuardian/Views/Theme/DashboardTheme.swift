import SwiftUI

enum DashboardTheme {
    // Core palette
    static let background = Color(red: 11 / 255, green: 13 / 255, blue: 15 / 255)      // #0B0D0F
    static let sidebarBackground = Color(red: 14 / 255, green: 16 / 255, blue: 19 / 255)
    static let cardBackground = Color(red: 21 / 255, green: 24 / 255, blue: 28 / 255)  // #15181C
    static let elevatedBackground = Color(red: 28 / 255, green: 32 / 255, blue: 38 / 255)
    static let accent = Color(red: 82 / 255, green: 245 / 255, blue: 174 / 255)        // #52F5AE

    // Subtle borders & dividers
    static let cardBorder = Color.white.opacity(0.06)
    static let divider = Color.white.opacity(0.07)

    // Semantic colors harmonized with #0B0D0F
    static let warning = Color(red: 245 / 255, green: 185 / 255, blue: 82 / 255)
    static let critical = Color(red: 245 / 255, green: 101 / 255, blue: 101 / 255)

    // Text hierarchy
    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.38)

    static let cardCornerRadius: CGFloat = 16

    static func statusColor(for status: BatteryStatus?) -> Color {
        guard let status else {
            return textTertiary
        }

        switch status.chargingState {
        case .charging, .charged:
            return accent
        case .notCharging:
            return accent.opacity(0.85)
        case .discharging:
            if let percentage = status.percentage {
                if percentage <= 10 {
                    return critical
                }
                if percentage <= 20 {
                    return warning
                }
            }
            return accent
        case .unknown:
            return textTertiary
        }
    }
}

private struct DashboardCardModifier: ViewModifier {
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: DashboardTheme.cardCornerRadius, style: .continuous)
                    .fill(DashboardTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DashboardTheme.cardCornerRadius, style: .continuous)
                    .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
            )
    }
}

extension View {
    func dashboardCard(padding: CGFloat = 18) -> some View {
        modifier(DashboardCardModifier(padding: padding))
    }
}
