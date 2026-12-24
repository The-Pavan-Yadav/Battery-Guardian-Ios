# Battery Guardian (macOS)

A native macOS 14+ menu bar application for MacBook battery monitoring, built with Swift, SwiftUI (`MenuBarExtra`), and Apple's `IOKit` framework using MVVM architecture.

> **Note:** Despite the repository name, this project is exclusively a native **macOS** application. No iOS target is included.

## Features (Initial Release)

- Displays the real internal battery percentage from `IOKit.ps` in the macOS menu bar
- Displays live charging status (`Charging`, `On Battery`, `Fully Charged`, `Plugged In · Not Charging`)
- Subscribes to live power source updates via `IOPSNotificationCreateRunLoopSource`
- Never displays placeholder battery percentages (shows `--` and a clear status message if no internal battery is detected)
- Runs as a native `LSUIElement` menu bar app following Apple's Human Interface Guidelines

## Architecture & Project Structure

```text
BatteryGuardian/
├── App/
│   ├── BatteryGuardianApp.swift       # SwiftUI MenuBarExtra entry point
│   └── BatteryGuardian.entitlements   # App Sandbox entitlements
├── Models/
│   └── BatteryStatus.swift            # Battery state model & SF Symbol mapping
├── Services/
│   ├── BatteryMonitoring.swift        # Monitoring protocol & error types
│   └── IOKitBatteryService.swift      # Apple IOKit.ps implementation
├── ViewModels/
│   └── BatteryMenuBarViewModel.swift  # @Observable MVVM view model
├── Views/
│   ├── MenuBarLabelView.swift         # Compact menu bar icon + percentage
│   └── BatteryPopoverView.swift       # Native menu bar popover
└── Resources/
    ├── Assets.xcassets/               # AppIcon & AccentColor placeholders
    └── Info.plist                     # LSUIElement macOS configuration
Tests/
└── BatteryGuardianTests/
    └── BatteryMenuBarViewModelTests.swift
```

## Requirements

- macOS 14.0 (Sonoma) or later
- Xcode 15.0 or later

## Building & Testing

Open `BatteryGuardian.xcodeproj` in Xcode, select the **BatteryGuardian** scheme, and press **⌘R** to run or **⌘U** to test.

From the command line on macOS:

```bash
xcodebuild build \
  -project BatteryGuardian.xcodeproj \
  -scheme BatteryGuardian \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild test \
  -project BatteryGuardian.xcodeproj \
  -scheme BatteryGuardian \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO
```

## CI

GitHub Actions builds and runs the macOS unit tests automatically via `.github/workflows/macos-ci.yml` on pushes and pull requests to `main`.
