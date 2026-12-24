import SwiftUI

struct MenuBarLabelView: View {
    let viewModel: BatteryMenuBarViewModel

    var body: some View {
        HStack(spacing: 4) {
            switch viewModel.menuBarDisplayMode {
            case .iconAndPercentage:
                Image(systemName: viewModel.menuBarSymbolName)
                Text(viewModel.menuBarPercentageText)
                    .monospacedDigit()
            case .iconOnly:
                Image(systemName: viewModel.menuBarSymbolName)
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
