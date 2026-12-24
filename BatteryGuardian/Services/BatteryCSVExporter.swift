import Foundation

enum BatteryCSVExporter {
    static func export(
        records: [HistoricalBatteryRecord],
        temperatureUnit: TemperatureUnit
    ) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let tempHeader = "temperature_\(temperatureUnit == .celsius ? "c" : "f")"
        let header = [
            "timestamp",
            "event_type",
            "percentage",
            "charging_state",
            "power_source",
            "charger_connected",
            "net_power_watts",
            "voltage_mv",
            "amperage_ma",
            "health_percentage",
            "degradation_percentage",
            "design_capacity_mah",
            "full_charge_capacity_mah",
            "cycle_count",
            tempHeader,
            "battery_condition"
        ].joined(separator: ",")

        var lines: [String] = [header]
        lines.reserveCapacity(records.count + 1)

        for record in records {
            let tempString: String
            if let tempC = record.temperatureCelsius {
                tempString = String(format: "%.2f", temperatureUnit.convert(fromCelsius: tempC))
            } else {
                tempString = ""
            }

            let fields: [String] = [
                isoFormatter.string(from: record.timestamp),
                record.eventType.rawValue,
                record.percentage.map(String.init) ?? "",
                record.chargingState.rawValue,
                record.powerSource.rawValue,
                record.isChargerConnected.map { $0 ? "true" : "false" } ?? "",
                record.netPowerWatts.map { String(format: "%.3f", $0) } ?? "",
                record.voltageMillivolts.map(String.init) ?? "",
                record.amperageMilliamps.map(String.init) ?? "",
                record.healthPercentage.map(String.init) ?? "",
                record.degradationPercentage.map { String(format: "%.2f", $0) } ?? "",
                record.designCapacityMAh.map(String.init) ?? "",
                record.fullChargeCapacityMAh.map(String.init) ?? "",
                record.cycleCount.map(String.init) ?? "",
                tempString,
                record.batteryCondition ?? ""
            ]

            lines.append(fields.map(escapeCSVField).joined(separator: ","))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func escapeCSVField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else {
            return value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
