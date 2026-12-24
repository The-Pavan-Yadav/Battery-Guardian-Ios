import SwiftUI

struct MenuBarLabelView: View {
    let viewModel: BatteryMenuBarViewModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: viewModel.menuBarSymbolName)
            Text(viewModel.menuBarPercentageText)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewModel.accessibilitySummary)
    }
}
