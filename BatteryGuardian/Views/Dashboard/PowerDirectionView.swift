import SwiftUI

struct PowerDirectionView: View {
    let direction: PowerFlowDirection
    let tintColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var isActiveFlow: Bool {
        direction == .intoBattery || direction == .fromBattery
    }

    var body: some View {
        HStack(spacing: 12) {
            nodeBadge(
                symbol: leftSymbol,
                label: leftLabel,
                highlighted: direction == .intoBattery || direction == .idle
            )

            flowArrow

            nodeBadge(
                symbol: rightSymbol,
                label: rightLabel,
                highlighted: isActiveFlow
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DashboardTheme.background)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(DashboardTheme.cardBorder, lineWidth: 1)
                )
        )
        .onAppear { updatePulse() }
        .onChange(of: direction) { _, _ in updatePulse() }
        .onChange(of: reduceMotion) { _, _ in updatePulse() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(direction.title). \(direction.routeDescription)")
    }

    private var leftSymbol: String {
        switch direction {
        case .intoBattery, .idle:
            return "powerplug.fill"
        case .fromBattery:
            return "battery.75percent"
        case .unavailable:
            return "questionmark.circle"
        }
    }

    private var leftLabel: String {
        switch direction {
        case .intoBattery, .idle:
            return "Adapter"
        case .fromBattery:
            return "Battery"
        case .unavailable:
            return "Source"
        }
    }

    private var rightSymbol: String {
        switch direction {
        case .intoBattery:
            return "battery.100percent.bolt"
        case .fromBattery, .idle:
            return "laptopcomputer"
        case .unavailable:
            return "battery.0percent"
        }
    }

    private var rightLabel: String {
        switch direction {
        case .intoBattery:
            return "Battery"
        case .fromBattery, .idle:
            return "MacBook"
        case .unavailable:
            return "Unavailable"
        }
    }

    private var flowArrow: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isActiveFlow ? tintColor : DashboardTheme.textTertiary)
                    .opacity(arrowOpacity(for: index))
            }
        }
        .frame(width: 38)
    }

    private func arrowOpacity(for index: Int) -> Double {
        if direction == .unavailable {
            return 0.25
        }
        if !isActiveFlow {
            return 0.45
        }
        if reduceMotion {
            return 0.85
        }
        switch index {
        case 0:
            return pulse ? 0.35 : 0.95
        case 1:
            return pulse ? 0.95 : 0.55
        default:
            return pulse ? 0.95 : 0.35
        }
    }

    private func nodeBadge(symbol: String, label: String, highlighted: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(highlighted ? tintColor : DashboardTheme.textTertiary)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill((highlighted ? tintColor : Color.white).opacity(0.10))
                )

            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(highlighted ? DashboardTheme.textSecondary : DashboardTheme.textTertiary)
        }
        .frame(width: 60)
    }

    private func updatePulse() {
        if isActiveFlow && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulse = false
            }
        }
    }
}
