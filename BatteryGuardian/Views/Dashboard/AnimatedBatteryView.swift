import SwiftUI

struct AnimatedBatteryView: View {
    let percentage: Int?
    let chargingState: ChargingState
    let tintColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private let bodyWidth: CGFloat = 196
    private let bodyHeight: CGFloat = 94
    private let inset: CGFloat = 7

    private var fillFraction: CGFloat {
        guard let percentage else { return 0 }
        return CGFloat(min(max(percentage, 0), 100)) / 100.0
    }

    private var isCharging: Bool {
        chargingState == .charging
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.03))
                    .frame(width: bodyWidth, height: bodyHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 2.5)
                    )

                // Ambient glow when actively charging
                if isCharging {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(tintColor.opacity(isPulsing ? 0.14 : 0.05))
                        .frame(width: bodyWidth, height: bodyHeight)
                        .blur(radius: 14)
                        .allowsHitTesting(false)
                }

                // Battery charge fill
                if let _ = percentage, fillFraction > 0 {
                    let maxFillWidth = bodyWidth - (inset * 2)
                    let minVisibleWidth: CGFloat = 10
                    let targetWidth = max(maxFillWidth * fillFraction, minVisibleWidth)

                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tintColor.opacity(isCharging && isPulsing ? 0.98 : 0.88),
                                    tintColor.opacity(0.68)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: targetWidth, height: bodyHeight - (inset * 2))
                        .padding(.leading, inset)
                        .shadow(color: tintColor.opacity(isCharging ? 0.35 : 0.18), radius: 10, x: 0, y: 0)
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.65),
                            value: percentage
                        )
                }

                // Center state glyph
                centerOverlay
                    .frame(width: bodyWidth, height: bodyHeight)
            }

            // Battery terminal cap
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white.opacity(0.22))
                .frame(width: 7, height: 32)
        }
        .accessibilityHidden(true)
        .onAppear {
            updatePulseAnimation()
        }
        .onChange(of: chargingState) { _, _ in
            updatePulseAnimation()
        }
        .onChange(of: reduceMotion) { _, _ in
            updatePulseAnimation()
        }
    }

    @ViewBuilder
    private var centerOverlay: some View {
        if percentage == nil {
            Image(systemName: "minus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(DashboardTheme.textTertiary)
        } else if isCharging {
            Image(systemName: "bolt.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: Color.black.opacity(0.35), radius: 4, x: 0, y: 1)
                .scaleEffect(isPulsing ? 1.06 : 0.96)
        } else if chargingState == .charged {
            Image(systemName: "checkmark")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Color(red: 11 / 255, green: 13 / 255, blue: 15 / 255).opacity(0.85))
        }
    }

    private func updatePulseAnimation() {
        if isCharging && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.25)) {
                isPulsing = false
            }
        }
    }
}
