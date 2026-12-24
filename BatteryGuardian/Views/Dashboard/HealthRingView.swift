import SwiftUI

struct HealthRingView: View {
    let healthPercentage: Int?
    let tintColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let diameter: CGFloat = 148
    private let lineWidth: CGFloat = 13

    private var progress: Double {
        guard let healthPercentage else { return 0 }
        return Double(min(max(healthPercentage, 0), 100)) / 100.0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: lineWidth)

            if healthPercentage != nil {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                tintColor.opacity(0.65),
                                tintColor
                            ]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tintColor.opacity(0.28), radius: 8, x: 0, y: 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: progress)
            }

            VStack(spacing: 2) {
                Text(healthPercentage.map { "\($0)%" } ?? "--")
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(healthPercentage != nil ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)
                    .contentTransition(.numericText())

                Text("Health")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(healthPercentage.map { "Battery health \($0) percent" } ?? "Battery health unavailable")
    }
}
