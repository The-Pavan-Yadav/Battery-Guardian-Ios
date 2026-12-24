import Foundation
import IOKit
import IOKit.ps

final class IOKitBatteryService: BatteryMonitoring {
    enum TemperatureEncoding: Equatable, Sendable {
        /// Hundredths of °C (e.g. 3750 == 37.5 °C).
        case centiCelsius
        /// Legacy Intel centi-Kelvin (>= 20_000, e.g. 30455 == 31.4 °C) vs modern centi-Celsius (< 20_000).
        case autoDetectTopLevel
    }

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

        let registryProperties = Self.readTargetedBatteryProperties()
        let adapterDetails = Self.readExternalAdapterDetails()

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else {
                continue
            }

            let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true
            guard isPresent else {
                return .failure(.batteryInfoUnavailable)
            }

            return .success(
                Self.parseStatus(
                    from: description,
                    registryProperties: registryProperties,
                    externalAdapterDetails: adapterDetails
                )
            )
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
        packBatteryData: [String: Any]? = nil,
        externalAdapterDetails: [String: Any]? = nil,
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

        let batteryData = registryProperties?["BatteryData"] as? [String: Any]
        let effectivePackData = packBatteryData ?? (registryProperties?["PackBatteryData"] as? [String: Any])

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
            ?? positiveIntValue(from: batteryData?["Voltage"])
            ?? positiveIntValue(from: effectivePackData?["Voltage"])
        let amperageMA = signedInt64Value(from: registryProperties?["InstantAmperage"])
            ?? signedInt64Value(from: registryProperties?["Amperage"])
            ?? signedInt64Value(from: batteryData?["InstantAmperage"])
            ?? signedInt64Value(from: batteryData?["Amperage"])

        let netPowerWatts: Double?
        if let voltageMV, let amperageMA {
            netPowerWatts = (Double(voltageMV) / 1000.0) * (Double(amperageMA) / 1000.0)
        } else {
            netPowerWatts = nil
        }

        let designCapacityMAh = firstPositiveInt(
            key: "DesignCapacity",
            topLevel: registryProperties,
            batteryData: batteryData,
            packData: effectivePackData
        )

        // Prefer NominalChargeCapacity (closest to macOS Maximum Capacity on Apple Silicon),
        // then AppleRawMaxCapacity, then FullChargeCapacity, then legacy Intel MaxCapacity (> 100).
        let nominalCapacity = firstPositiveInt(
            key: "NominalChargeCapacity",
            topLevel: registryProperties,
            batteryData: batteryData,
            packData: effectivePackData
        )
        let rawMaxCapacity = firstPositiveInt(
            key: "AppleRawMaxCapacity",
            topLevel: registryProperties,
            batteryData: batteryData,
            packData: effectivePackData
        )
        let fccCapacity = firstPositiveInt(
            key: "FullChargeCapacity",
            topLevel: registryProperties,
            batteryData: batteryData,
            packData: effectivePackData
        )
        let fullChargeCapacityMAh: Int?
        if let nominalCapacity, nominalCapacity > 100 {
            fullChargeCapacityMAh = nominalCapacity
        } else if let rawMaxCapacity, rawMaxCapacity > 100 {
            fullChargeCapacityMAh = rawMaxCapacity
        } else if let fccCapacity, fccCapacity > 100 {
            fullChargeCapacityMAh = fccCapacity
        } else if let legacyMax = positiveIntValue(from: registryProperties?["MaxCapacity"]), legacyMax > 100 {
            fullChargeCapacityMAh = legacyMax
        } else {
            fullChargeCapacityMAh = nil
        }

        let healthPercentage: Int?
        let degradationPercentage: Double?
        if let fullChargeCapacityMAh,
           let designCapacityMAh,
           BatteryStatus.areComparableCapacities(designMAh: designCapacityMAh, fullChargeMAh: fullChargeCapacityMAh) {
            let ratio = (Double(fullChargeCapacityMAh) / Double(designCapacityMAh)) * 100.0
            let clampedRatio = min(max(ratio, 0.0), 100.0)
            healthPercentage = Int(clampedRatio.rounded())
            degradationPercentage = max(0.0, 100.0 - clampedRatio)
        } else {
            healthPercentage = nil
            degradationPercentage = nil
        }

        let cycleCount = positiveOrZeroIntValue(from: registryProperties?["CycleCount"])
            ?? positiveOrZeroIntValue(from: batteryData?["CycleCount"])
            ?? positiveOrZeroIntValue(from: effectivePackData?["CycleCount"])

        let batteryCondition = nonEmptyString(from: description[kIOPSBatteryHealthConditionKey])
            ?? nonEmptyString(from: description[kIOPSBatteryHealthKey])

        // Prefer BatteryData / AppleSmartBatteryPack.BatteryData / VirtualTemperature (centi-Celsius: raw / 100.0).
        // Fall back to top-level AppleSmartBattery.Temperature using centi-Kelvin for legacy Intel (>= 20_000)
        // and centi-Celsius for modern Apple Silicon (< 20_000).
        let temperatureCelsius =
            parseTemperatureCelsius(from: batteryData?["Temperature"], encoding: .centiCelsius)
            ?? parseTemperatureCelsius(from: effectivePackData?["Temperature"], encoding: .centiCelsius)
            ?? parseTemperatureCelsius(from: registryProperties?["VirtualTemperature"], encoding: .centiCelsius)
            ?? parseTemperatureCelsius(from: batteryData?["VirtualTemperature"], encoding: .centiCelsius)
            ?? parseTemperatureCelsius(from: effectivePackData?["VirtualTemperature"], encoding: .centiCelsius)
            ?? parseTemperatureCelsius(from: registryProperties?["Temperature"], encoding: .autoDetectTopLevel)

        let registryAdapterDetails = registryProperties?["AdapterDetails"] as? [String: Any]
        let adapterWatts: Int?
        if isChargerConnected == true {
            adapterWatts = positiveIntValue(from: registryAdapterDetails?["Watts"])
                ?? positiveIntValue(from: externalAdapterDetails?[kIOPSPowerAdapterWattsKey])
        } else {
            adapterWatts = nil
        }

        let timeToEmptyMinutes: Int?
        if chargingState == .discharging {
            timeToEmptyMinutes = validMinutes(from: description[kIOPSTimeToEmptyKey])
                ?? validMinutes(from: registryProperties?["AvgTimeToEmpty"])
                ?? validMinutes(from: batteryData?["AvgTimeToEmpty"])
                ?? validMinutes(from: registryProperties?["TimeRemaining"])
        } else {
            timeToEmptyMinutes = nil
        }

        let timeToFullMinutes: Int?
        if chargingState == .charging {
            timeToFullMinutes = validMinutes(from: description[kIOPSTimeToFullChargeKey])
                ?? validMinutes(from: registryProperties?["AvgTimeToFull"])
                ?? validMinutes(from: batteryData?["AvgTimeToFull"])
                ?? validMinutes(from: registryProperties?["TimeRemaining"])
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
            degradationPercentage: degradationPercentage,
            adapterWatts: adapterWatts,
            voltageMillivolts: voltageMV,
            amperageMilliamps: amperageMA,
            designCapacityMAh: designCapacityMAh,
            fullChargeCapacityMAh: fullChargeCapacityMAh,
            cycleCount: cycleCount,
            batteryCondition: batteryCondition,
            temperatureCelsius: temperatureCelsius,
            lastUpdated: now
        )
    }

    static func parseTemperatureCelsius(
        from rawValue: Any?,
        encoding: TemperatureEncoding = .autoDetectTopLevel
    ) -> Double? {
        guard let raw = positiveIntValue(from: rawValue) else {
            return nil
        }

        let celsius: Double
        switch encoding {
        case .centiCelsius:
            celsius = Double(raw) / 100.0
        case .autoDetectTopLevel:
            if raw >= 20_000 {
                // Legacy Intel centi-Kelvin (e.g. 30455 -> 31.4 °C)
                celsius = (Double(raw) / 100.0) - 273.15
            } else {
                // Modern Apple Silicon centi-Celsius (e.g. 3750 -> 37.5 °C)
                celsius = Double(raw) / 100.0
            }
        }

        guard celsius.isFinite, (-10.0...100.0).contains(celsius) else {
            return nil
        }
        return celsius
    }

    /// Reads only the specific IORegistry keys needed instead of copying the full property table,
    /// supporting Intel, Apple Silicon, and macOS 27+ AppleSmartBatteryPack layouts.
    private static func readTargetedBatteryProperties() -> [String: Any]? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return nil
        }

        let batteryService = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard batteryService != 0 else {
            return nil
        }
        defer { IOObjectRelease(batteryService) }

        let keys = [
            "ExternalConnected",
            "Voltage",
            "InstantAmperage",
            "Amperage",
            "DesignCapacity",
            "NominalChargeCapacity",
            "AppleRawMaxCapacity",
            "FullChargeCapacity",
            "MaxCapacity",
            "CycleCount",
            "Temperature",
            "VirtualTemperature",
            "AdapterDetails",
            "AvgTimeToEmpty",
            "AvgTimeToFull",
            "TimeRemaining",
            "BatteryData"
        ]

        var result: [String: Any] = [:]
        result.reserveCapacity(keys.count + 1)

        for key in keys {
            if let value = IORegistryEntryCreateCFProperty(
                batteryService,
                key as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() {
                result[key] = value
            }
        }

        // macOS 27+ may store Temperature, VirtualTemperature, and AppleRawMaxCapacity
        // inside AppleSmartBatteryPack.BatteryData.
        if let packMatching = IOServiceMatching("AppleSmartBatteryPack") {
            let packService = IOServiceGetMatchingService(kIOMainPortDefault, packMatching)
            if packService != 0 {
                defer { IOObjectRelease(packService) }
                if let packData = IORegistryEntryCreateCFProperty(
                    packService,
                    "BatteryData" as CFString,
                    kCFAllocatorDefault,
                    0
                )?.takeRetainedValue() as? [String: Any] {
                    result["PackBatteryData"] = packData
                }
            }
        }

        return result.isEmpty ? nil : result
    }

    private static func readExternalAdapterDetails() -> [String: Any]? {
        IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
    }

    private static func firstPositiveInt(
        key: String,
        topLevel: [String: Any]?,
        batteryData: [String: Any]?,
        packData: [String: Any]?
    ) -> Int? {
        positiveIntValue(from: topLevel?[key])
            ?? positiveIntValue(from: batteryData?[key])
            ?? positiveIntValue(from: packData?[key])
    }

    private static func nonEmptyString(from rawValue: Any?) -> String? {
        guard let string = rawValue as? String else {
            return nil
        }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func validMinutes(from rawValue: Any?) -> Int? {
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
