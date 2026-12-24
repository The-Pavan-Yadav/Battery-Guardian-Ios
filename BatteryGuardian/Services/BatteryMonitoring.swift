import Foundation

enum BatteryServiceError: LocalizedError, Equatable, Sendable {
    case powerSourcesUnavailable
    case batteryInfoUnavailable

    var errorDescription: String? {
        switch self {
        case .powerSourcesUnavailable:
            return "Unable to read power source information from macOS."
        case .batteryInfoUnavailable:
            return "No internal battery was detected on this Mac."
        }
    }
}

protocol BatteryMonitoring: AnyObject {
    func readBatteryStatus() -> Result<BatteryStatus, BatteryServiceError>
    func startMonitoring(onChange: @escaping @Sendable () -> Void)
    func stopMonitoring()
}
