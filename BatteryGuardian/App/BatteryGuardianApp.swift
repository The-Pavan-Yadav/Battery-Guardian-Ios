import SwiftUI

@main
struct BatteryGuardianApp: App {
    @State private var viewModel = BatteryMenuBarViewModel()

    var body: some Scene {
        Window("Battery Guardian", id: "dashboard") {
            DashboardRootView(viewModel: viewModel)
        }
        .defaultSize(width: 1060, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            BatteryPopoverView(viewModel: viewModel)
        } label: {
            MenuBarLabelView(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)
    }
}
