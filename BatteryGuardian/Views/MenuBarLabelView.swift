import SwiftUI

struct MenuBarLabelView: View {
    let viewModel: BatteryMenuBarViewModel

    private var iconView: some View {
        HStack(spacing: 2) {
            Image("MenuBarIcon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)

            if viewModel.status?.chargingState == .charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8.5, weight: .bold))
            }
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            switch viewModel.menuBarDisplayMode {
            case .iconAndPercentage:
                iconView
                Text(viewModel.menuBarPercentageText)
                    .monospacedDigit()
            case .iconOnly:
                iconView
            case .percentageOnly:
                Text(viewModel.menuBarPercentageText)
                    .monospacedDigit()
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewModel.accessibilitySummary)
    }
}
