import Foundation
import IOKit.ps

final class IOKitBatteryService: BatteryMonitoring {
    private var runLoopSource: CFRunLoopSource?
    private var onChange: (@Sendable () -> Void)?

    deinit {
        stopMonitoring()
    }

    func readBatteryStatus() -> Result<BatteryStatus, BatteryServiceError> {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return .failure(.powerSourcesUnavailable)
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else {
                continue
            }

            let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true
            guard isPresent else {
                return .failure(.batteryInfoUnavailable)
            }

            return .success(Self.parseStatus(from: description))
        }

        return .failure(.batteryInfoUnavailable)
    }

    func startMonitoring(onChange: @escaping @Sendable () -> Void) {
        stopMonitoring()
        self.onChange = onChange

        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource(powerSourceCallback, context)?.takeRetainedValue() else {
            self.onChange = nil
            return
        }

        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stopMonitoring() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            runLoopSource = nil
        }
        onChange = nil
    }

    fileprivate func handlePowerSourceChange() {
        onChange?()
    }

    static func parseStatus(from description: [String: Any], now: Date = .now) -> BatteryStatus {
        let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true

        let percentage: Int?
        if let currentCapacity = intValue(from: description[kIOPSCurrentCapacityKey]),
           let maxCapacity = intValue(from: description[kIOPSMaxCapacityKey]),
           maxCapacity > 0 {
            let computed = (Double(currentCapacity) / Double(maxCapacity)) * 100.0
            percentage = min(max(Int(computed.rounded()), 0), 100)
        } else {
            percentage = nil
        }

        let powerSource: PowerSourceType
        switch description[kIOPSPowerSourceStateKey] as? String {
        case kIOPSACPowerValue:
            powerSource = .acPower
        case kIOPSBatteryPowerValue:
            powerSource = .battery
        default:
            powerSource = .unknown
        }

        let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        let isCharged = description[kIOPSIsChargedKey] as? Bool ?? false

        let chargingState: ChargingState
        if isCharging {
            chargingState = .charging
        } else if isCharged && powerSource == .acPower {
            chargingState = .charged
        } else if powerSource == .battery {
            chargingState = .discharging
        } else if powerSource == .acPower {
            chargingState = .notCharging
        } else {
            chargingState = .unknown
        }

        return BatteryStatus(
            percentage: percentage,
            chargingState: chargingState,
            powerSource: powerSource,
            isBatteryPresent: isPresent,
            lastUpdated: now
        )
    }

    private static func intValue(from rawValue: Any?) -> Int? {
        if let intValue = rawValue as? Int {
            return intValue
        }
        if let number = rawValue as? NSNumber {
            return number.intValue
        }
        return nil
    }
}

private let powerSourceCallback: IOPowerSourceCallbackType = { context in
    guard let context else { return }
    let service = Unmanaged<IOKitBatteryService>.fromOpaque(context).takeUnretainedValue()
    service.handlePowerSourceChange()
}
