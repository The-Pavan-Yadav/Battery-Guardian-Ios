import SwiftUI

@main
struct BatteryGuardianApp: App {
    @State private var viewModel = BatteryMenuBarViewModel()

    var body: some Scene {
        MenuBarExtra {
            BatteryPopoverView(viewModel: viewModel)
        } label: {
            MenuBarLabelView(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)
    }
}
