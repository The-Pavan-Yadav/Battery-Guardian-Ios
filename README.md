<p align="center">
  <img src="docs/app-icon.png" width="128" height="128" alt="Battery Guardian macOS App Icon" />
</p>

<h1 align="center">Battery Guardian for macOS</h1>

<p align="center">
  A minimalist, 100% offline, read-only MacBook battery monitoring and analytics app built with Swift, SwiftUI, Swift Charts, SQLite, and Apple IOKit.
</p>

<p align="center">
  <strong>Version:</strong> 0.6.0 (Beta) &nbsp;·&nbsp;
  <strong>Platform:</strong> macOS 14.0+ (Universal: Apple Silicon &amp; Intel) &nbsp;·&nbsp;
  <strong>Developer:</strong> Pavan Yadav
</p>

> **Note:** Despite the repository name (`Battery-Guardian-Ios`), this project is exclusively a native **macOS** application. There is no iOS target.

---

## Design Philosophy

- **Strictly read-only telemetry:** Real readings from `IOKit.ps` and `AppleSmartBattery` / `AppleSmartBatteryPack`. Unsupported metrics are honestly displayed as `Unavailable`.
- **Zero clutter or side effects:** No notifications, no alerts or reminders, no charging limits or power controls, no advertisements, and no cloud services.
- **Native macOS efficiency:** Runs as an `LSUIElement` menu bar app with a monochrome template icon, event-driven power-source callbacks (`IOPSNotificationCreateRunLoopSource`), off-main-thread SQLite persistence, and low-frequency historical sampling.
- **Minimalist dark UI:** `#0B0D0F` background, `#15181C` cards, `#52F5AE` mint-green accents, SF Pro typography, and native Swift Charts.

---

## Dashboard Screenshots

> *Screenshots below were rendered on headless macOS 15 CI using an offscreen `NSHostingView` window and test-only fixture data solely for documentation preview. The production app never contains simulated or placeholder battery readings.*

### Overview & Battery Health
| Overview | Battery Health |
| :---: | :---: |
| ![Overview Dashboard](docs/screenshots/01-overview.png) | ![Battery Health Dashboard](docs/screenshots/02-battery-health.png) |

### Analytics, Charging & Settings
| Analytics | Charging |
| :---: | :---: |
| ![Analytics Dashboard](docs/screenshots/03-analytics.png) | ![Charging Dashboard](docs/screenshots/04-charging.png) |

| Settings |
| :---: |
| ![Settings Dashboard](docs/screenshots/05-settings.png) |

---

## Features

- **Menu Bar Extra:** Custom monochrome template shield-and-battery icon (automatically adapts to light and dark menu bars), charging bolt indicator, and monospaced percentage. Configurable display modes: *Icon and Percentage*, *Icon Only*, or *Percentage Only*.
- **Overview:** Animated battery gauge, charge percentage, charging/discharging status, net battery power (W), charger connection state, health percentage, remaining runtime / time-until-full estimates, and live session graph.
- **Battery Health:** Circular health indicator, degradation percentage, design capacity (mAh), full charge capacity (mAh), cycle count, macOS battery condition, battery temperature (°C/°F), and visual capacity comparison.
- **Analytics:** `1H`, `24H`, `7D`, and `30D` interactive Swift Charts for battery percentage, net power flow, and health/capacity trends, plus charging session duration, average discharge rate, peak charge/discharge power, gap-aware segmentation, and sleep/wake handling.
- **Charging:** Real-time charging state, power flow direction indicator, rated adapter wattage distinguished from actual net battery power, pack voltage (V), amperage (mA/A), time until full, and live charging power graph.
- **Settings:** Launch at Login (`SMAppService.mainApp`), menu bar display mode, temperature unit (°C/°F), dashboard refresh interval, historical sampling interval (`1m`, `5m`, `15m`, `30m`), retention policy, CSV export (`NSSavePanel`), clear history and restore defaults confirmations, and dynamic About info.

---

## Installation (Beta DMG)

### 1. Download the Beta Installer
Download these files from the latest successful **`macOS CI`** workflow run artifact (`BatteryGuardian-beta-universal-dmg`):

- `BatteryGuardian-0.6.0-beta-universal.dmg`
- `BatteryGuardian-0.6.0-beta-universal.dmg.sha256`
- `signing-and-notarization-status.txt`

*(No public GitHub release has been published yet.)*

### 2. Verify the SHA-256 Checksum
From the folder containing both downloaded files:

```bash
shasum -a 256 -c BatteryGuardian-0.6.0-beta-universal.dmg.sha256
```

Expected output:

```text
BatteryGuardian-0.6.0-beta-universal.dmg: OK
```

### 3. Install via Drag-and-Drop
1. Double-click `BatteryGuardian-0.6.0-beta-universal.dmg` to mount the volume.
2. Drag **Battery Guardian** onto the **Applications** shortcut.
3. Eject the mounted **Battery Guardian** disk image.

### 4. First Launch (Gatekeeper Notice for Unnotarized Beta)
Because beta builds are produced without paid Apple Developer ID credentials, they are **ad-hoc signed** and **not notarized**. On first launch, macOS Gatekeeper may display an *"Apple could not verify BatteryGuardian.app"* warning.

To open the verified beta build:
1. Open **System Settings → Privacy & Security**.
2. Scroll down to the security message for **BatteryGuardian** and click **Open Anyway**.
3. Confirm when prompted.

*(Alternatively, after verifying the SHA-256 checksum, you may inspect or clear the quarantine attribute on your own Mac if preferred.)*

---

## Signing & Notarization Status

| Property | Beta Build Status (`v0.6.0`) |
| :--- | :--- |
| **Architectures** | Universal (`arm64` + `x86_64`) |
| **Code Signing** | Ad-hoc signed (`--sign -`) with App Sandbox & Hardened Runtime |
| **Developer ID** | Not present (no paid Apple Developer account required for beta) |
| **Notarization** | **Not notarized** |
| **Gatekeeper (`spctl`)** | Fails assessment until signed with Developer ID & notarized |

Every GitHub Actions run verifies both architectures (`lipo -archs`), mounts and checks the DMG (`hdiutil verify` + `codesign --verify --deep --strict`), validates `Info.plist`, confirms the SHA-256 checksum, and writes the exact signing/notarization output to `signing-and-notarization-status.txt` and the workflow step summary.

---

## Hardware Compatibility & Known Limitations

- **Supported OS:** macOS 14.0 (Sonoma) or later.
- **Supported Macs:** Universal binary runs natively on both **Apple Silicon** (`arm64`: M1–M4+) and **Intel** (`x86_64`) MacBooks.
- **Desktop Macs (Mac mini, iMac, Mac Studio, Mac Pro):** Have no internal battery; the app cleanly displays unavailable/no-battery messaging without fabricating values.
- **Temperature unit caveat:** `BatteryData["Temperature"]`, `AppleSmartBatteryPack.BatteryData["Temperature"]`, and `VirtualTemperature` are parsed as centi-Celsius (`raw / 100.0`). Top-level `Temperature` auto-detects legacy Intel centi-Kelvin (`>= 20_000`) vs modern Apple Silicon centi-Celsius (`< 20_000`). Legacy **deci-Kelvin** values (~`2985` = `25.35 °C`) numerically overlap centi-Celsius (`2985` = `29.85 °C`), so live hardware verification via `ioreg` is recommended per Mac model.
- **Adapter vs battery power:** Connected adapter wattage reflects the charger's rated supply (`AdapterDetails["Watts"]` / `kIOPSPowerAdapterWattsKey`), while Net Battery Power is computed from pack voltage × signed amperage (`V × A`). During heavy load or when full, these values naturally differ.
- **CI Limitations:** Headless GitHub Actions runners lack physical batteries, chargers, lid-close hardware, and interactive Login Item prompts. See the testing checklist below.

---

## Privacy Statement

Battery Guardian is designed to be **completely private and offline**:

- **No network access:** The app contains no networking code and declares **zero** network entitlements. Its only App Sandbox entitlements (`BatteryGuardian/App/BatteryGuardian.entitlements`) are:
  - `com.apple.security.app-sandbox`
  - `com.apple.security.files.user-selected.read-write` (used solely when *you* export history as CSV via `NSSavePanel`)
- **No analytics, tracking, telemetry uploads, or ads.**
- **No notifications or background power modifications.**
- **Local storage only:** Historical records are stored exclusively in a local SQLite database inside the app's sandbox container (`~/Library/Containers/com.batteryguardian.macos/Data/Library/Application Support/BatteryGuardian/history.sqlite3`) and can be exported or permanently cleared anytime from Settings.

---

## Physical MacBook Testing Checklist

Before promoting `v0.6.0` beyond beta, verify these items on real MacBook hardware:

- [ ] Install from `BatteryGuardian-0.6.0-beta-universal.dmg` via drag-and-drop to `/Applications` after verifying SHA-256.
- [ ] Confirm native launch on **Apple Silicon (`arm64`)** and (if available) **Intel (`x86_64`)** hardware via Activity Monitor (`Kind: Apple` / `Intel`).
- [ ] Compare reported **Battery Temperature** against `ioreg -arn AppleSmartBattery -d1` (and `AppleSmartBatteryPack` on newer macOS) to verify the unit matches real cell temperature.
- [ ] Compare **Design Capacity**, **Full Charge Capacity**, **Cycle Count**, and **Condition** against *System Settings → Battery* and *System Information → Power*.
- [ ] Plug and unplug USB-C / MagSafe chargers; verify adapter rated wattage vs signed net battery power (`+` charging, `−` discharging) and menu bar charging bolt indicator.
- [ ] Verify **time to full** while charging and **remaining runtime** while discharging.
- [ ] Close the lid to sleep for >30 minutes, wake the MacBook, and confirm continuous wake recovery and clean chart gap/segment splits in **Analytics**.
- [ ] Toggle **Launch at Login** in Settings, verify System Settings approval state, log out/in (or reboot), and confirm quiet menu bar relaunch.
- [ ] Check **menu bar icon** alignment and contrast in both light and dark themes, and on a notched MacBook display.
- [ ] Test **Export CSV** via `NSSavePanel` inside App Sandbox and inspect the exported file in Numbers or Excel.
- [ ] Test **Clear History** and **Restore Defaults** confirmation dialogs and persistence across app restart.
- [ ] Run a multi-day background session and check Activity Monitor / Instruments for low CPU, flat memory usage (no leaks), and negligible Energy Impact.
- [ ] Verify **VoiceOver** navigation and window resizing down to `900×620`.

---

## Project Structure

```text
BatteryGuardian/
├── App/
│   ├── BatteryGuardianApp.swift         # SwiftUI MenuBarExtra & Dashboard window scene
│   └── BatteryGuardian.entitlements     # App Sandbox + user-selected CSV export only
├── Models/                              # BatteryStatus, AppPreferences, HistoricalBatteryRecord, DashboardSection
├── Resources/
│   ├── Assets.xcassets/
│   │   ├── AccentColor.colorset/
│   │   ├── AppIcon.appiconset/          # Full macOS icon set (16x16 through 1024x1024)
│   │   └── MenuBarIcon.imageset/        # Monochrome template menu bar icon (@1x/@2x/@3x)
│   └── Info.plist                       # LSUIElement configuration & copyright metadata
├── Services/                            # IOKit, SQLite3 store, analytics calculator, CSV exporter, login item, lifecycle
├── ViewModels/
│   └── BatteryMenuBarViewModel.swift    # @Observable MVVM coordinator with off-main-thread storageQueue
└── Views/
    ├── BatteryPopoverView.swift
    ├── MenuBarLabelView.swift           # Template MenuBarIcon + charging bolt + percentage
    ├── Theme/DashboardTheme.swift
    └── Dashboard/                       # Overview, BatteryHealth, Analytics, Charging, Settings & Charts
scripts/
└── build_dmg.sh                         # Universal DMG builder, mount/integrity verifier & SHA-256 generator
Tests/
└── BatteryGuardianTests/                # Unit, persistence, analytics, regression & CI snapshot tests
```

---

## Building & Testing From Source

Requires macOS 14.0+ and Xcode 15.0+ (CI uses macOS 15.8.3 / Xcode 16.4).

```bash
# Run unit tests
xcodebuild test \
  -project BatteryGuardian.xcodeproj \
  -scheme BatteryGuardian \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  DEVELOPMENT_TEAM=""

# Build Universal Release (arm64 + x86_64)
xcodebuild build \
  -project BatteryGuardian.xcodeproj \
  -scheme BatteryGuardian \
  -configuration Release \
  -derivedDataPath build/ReleaseUniversal \
  -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO

# Create & verify drag-and-drop DMG + SHA-256 checksum
./scripts/build_dmg.sh \
  build/ReleaseUniversal/Build/Products/Release/BatteryGuardian.app \
  0.6.0 \
  dist
```

---

## Author

Developed by **Pavan Yadav**.  
Copyright © 2026 Pavan Yadav. All rights reserved.
