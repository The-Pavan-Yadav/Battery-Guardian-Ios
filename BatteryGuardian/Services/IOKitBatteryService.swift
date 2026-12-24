import Foundation
import IOKit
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

        let registryProperties = Self.readSmartBatteryProperties()

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else {
                continue
            }

            let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true
            guard isPresent else {
                return .failure(.batteryInfoUnavailable)
            }

            return .success(Self.parseStatus(from: description, registryProperties: registryProperties))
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

    static func parseStatus(
        from description: [String: Any],
        registryProperties: [String: Any]? = nil,
        now: Date = .now
    ) -> BatteryStatus {
        let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true

        let percentage: Int?
        if let currentCapacity = positiveOrZeroIntValue(from: description[kIOPSCurrentCapacityKey]),
           let maxCapacity = positiveIntValue(from: description[kIOPSMaxCapacityKey]) {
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

        let externalConnected = registryProperties?["ExternalConnected"] as? Bool
        let isChargerConnected: Bool?
        if let externalConnected {
            isChargerConnected = externalConnected
        } else {
            switch powerSource {
            case .acPower:
                isChargerConnected = true
            case .battery:
                isChargerConnected = false
            case .unknown:
                isChargerConnected = nil
            }
        }

        let voltageMV = positiveIntValue(from: registryProperties?["Voltage"])
        let amperageMA = signedInt64Value(from: registryProperties?["InstantAmperage"])
            ?? signedInt64Value(from: registryProperties?["Amperage"])

        let netPowerWatts: Double?
        if let voltageMV, let amperageMA {
            netPowerWatts = (Double(voltageMV) / 1000.0) * (Double(amperageMA) / 1000.0)
        } else {
            netPowerWatts = nil
        }

        let batteryData = registryProperties?["BatteryData"] as? [String: Any]
        let designCapacityMAh = positiveIntValue(from: registryProperties?["DesignCapacity"])
            ?? positiveIntValue(from: batteryData?["DesignCapacity"])

        let rawMaxCapacity = positiveIntValue(from: registryProperties?["AppleRawMaxCapacity"])
            ?? positiveIntValue(from: batteryData?["AppleRawMaxCapacity"])
            ?? positiveIntValue(from: registryProperties?["NominalChargeCapacity"])
            ?? positiveIntValue(from: batteryData?["NominalChargeCapacity"])
        let fullChargeCapacityMAh: Int?
        if let rawMaxCapacity {
            fullChargeCapacityMAh = rawMaxCapacity
        } else if let legacyMax = positiveIntValue(from: registryProperties?["MaxCapacity"]), legacyMax > 100 {
            fullChargeCapacityMAh = legacyMax
        } else {
            fullChargeCapacityMAh = nil
        }

        let healthPercentage: Int?
        if let fullChargeCapacityMAh, let designCapacityMAh, designCapacityMAh > 0 {
            let ratio = (Double(fullChargeCapacityMAh) / Double(designCapacityMAh)) * 100.0
            healthPercentage = min(max(Int(ratio.rounded()), 0), 100)
        } else {
            healthPercentage = nil
        }

        let cycleCount = positiveOrZeroIntValue(from: registryProperties?["CycleCount"])
            ?? positiveOrZeroIntValue(from: batteryData?["CycleCount"])

        let adapterDetails = registryProperties?["AdapterDetails"] as? [String: Any]
        let adapterWatts = positiveIntValue(from: adapterDetails?["Watts"])

        let timeToEmptyMinutes: Int?
        if chargingState == .discharging {
            timeToEmptyMinutes = validMinutes(from: description[kIOPSTimeToEmptyKey])
                ?? validRegistryMinutes(from: registryProperties?["AvgTimeToEmpty"])
                ?? validRegistryMinutes(from: registryProperties?["TimeRemaining"])
        } else {
            timeToEmptyMinutes = nil
        }

        let timeToFullMinutes: Int?
        if chargingState == .charging {
            timeToFullMinutes = validMinutes(from: description[kIOPSTimeToFullChargeKey])
                ?? validRegistryMinutes(from: registryProperties?["AvgTimeToFull"])
                ?? validRegistryMinutes(from: registryProperties?["TimeRemaining"])
        } else {
            timeToFullMinutes = nil
        }

        return BatteryStatus(
            percentage: percentage,
            chargingState: chargingState,
            powerSource: powerSource,
            isBatteryPresent: isPresent,
            isChargerConnected: isChargerConnected,
            netPowerWatts: netPowerWatts,
            timeToEmptyMinutes: timeToEmptyMinutes,
            timeToFullMinutes: timeToFullMinutes,
            healthPercentage: healthPercentage,
            adapterWatts: adapterWatts,
            voltageMillivolts: voltageMV,
            amperageMilliamps: amperageMA,
            designCapacityMAh: designCapacityMAh,
            fullChargeCapacityMAh: fullChargeCapacityMAh,
            cycleCount: cycleCount,
            lastUpdated: now
        )
    }

    private static func readSmartBatteryProperties() -> [String: Any]? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return nil
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return nil
        }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
        guard result == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return dict
    }

    private static func validMinutes(from rawValue: Any?) -> Int? {
        guard let value = positiveIntValue(from: rawValue), value < 65_535 else {
            return nil
        }
        return value
    }

    private static func validRegistryMinutes(from rawValue: Any?) -> Int? {
        guard let value = positiveIntValue(from: rawValue), value < 65_535 else {
            return nil
        }
        return value
    }

    private static func positiveIntValue(from rawValue: Any?) -> Int? {
        guard let value = positiveOrZeroIntValue(from: rawValue), value > 0 else {
            return nil
        }
        return value
    }

    private static func positiveOrZeroIntValue(from rawValue: Any?) -> Int? {
        guard let rawValue else { return nil }
        if let intValue = rawValue as? Int {
            return intValue >= 0 ? intValue : nil
        }
        if let number = rawValue as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return nil
            }
            let intValue = number.intValue
            return intValue >= 0 ? intValue : nil
        }
        return nil
    }

    static func signedInt64Value(from rawValue: Any?) -> Int64? {
        guard let rawValue else { return nil }
        if let intValue = rawValue as? Int64 {
            return intValue
        }
        if let uintValue = rawValue as? UInt64 {
            return Int64(bitPattern: uintValue)
        }
        if let intValue = rawValue as? Int {
            return Int64(intValue)
        }
        if let number = rawValue as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return nil
            }
            return Int64(bitPattern: number.uint64Value)
        }
        return nil
    }
}

private let powerSourceCallback: IOPowerSourceCallbackType = { context in
    guard let context else { return }
    let service = Unmanaged<IOKitBatteryService>.fromOpaque(context).takeUnretainedValue()
    service.handlePowerSourceChange()
}
