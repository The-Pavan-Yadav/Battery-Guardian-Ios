import Foundation
import SQLite3

enum BatteryStorageError: LocalizedError, Equatable, Sendable {
    case openFailed(String)
    case schemaFailed(String)
    case writeFailed(String)
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let message):
            return "Unable to open local history database: \(message)"
        case .schemaFailed(let message):
            return "Unable to initialize history schema: \(message)"
        case .writeFailed(let message):
            return "Unable to save battery record: \(message)"
        case .readFailed(let message):
            return "Unable to read battery history: \(message)"
        }
    }
}

protocol BatteryHistoryStoring: AnyObject, Sendable {
    func insert(_ record: HistoricalBatteryRecord) -> Result<Bool, BatteryStorageError>
    func fetchRecords(from startDate: Date?, to endDate: Date?) -> Result<[HistoricalBatteryRecord], BatteryStorageError>
    func latestRecord() -> Result<HistoricalBatteryRecord?, BatteryStorageError>
    func recordCount() -> Result<Int, BatteryStorageError>
    func pruneRecords(olderThan cutoffDate: Date) -> Result<Int, BatteryStorageError>
    func clearAllRecords() -> Result<Void, BatteryStorageError>
    func databaseSizeBytes() -> Int64?
}

final class SQLiteBatteryHistoryStore: BatteryHistoryStoring, @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private static let duplicateWindowSeconds: TimeInterval = 1.0

    private let lock = NSLock()
    private let fileURL: URL?
    private var db: OpaquePointer?

    static func defaultDatabaseURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("BatteryGuardian", isDirectory: true)
            .appendingPathComponent("history.sqlite3")
    }

    init(fileURL: URL? = SQLiteBatteryHistoryStore.defaultDatabaseURL()) throws {
        self.fileURL = fileURL

        if let fileURL {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let path = fileURL?.path ?? ":memory:"
        var handle: OpaquePointer?
        let openResult = sqlite3_open_v2(
            path,
            &handle,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard openResult == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
            if let handle { sqlite3_close(handle) }
            throw BatteryStorageError.openFailed(message)
        }

        self.db = handle
        try configureAndCreateSchema()
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
        lock.unlock()
    }

    func insert(_ record: HistoricalBatteryRecord) -> Result<Bool, BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        if let latest = try? fetchLatestLocked(db: db), shouldSkipDuplicate(new: record, previous: latest) {
            return .success(false)
        }

        let sql = """
        INSERT OR IGNORE INTO battery_history (
            timestamp_ms,
            event_type,
            percentage,
            charging_state,
            power_source,
            is_charger_connected,
            net_power_watts,
            voltage_mv,
            amperage_ma,
            health_percentage,
            degradation_percentage,
            design_capacity_mah,
            full_charge_capacity_mah,
            cycle_count,
            temperature_c,
            battery_condition
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            return .failure(.writeFailed(String(cString: sqlite3_errmsg(db))))
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int64(statement, 1, record.timestampMilliseconds)
        bindText(record.eventType.rawValue, to: statement, index: 2)
        bindOptionalInt(record.percentage, to: statement, index: 3)
        bindText(record.chargingState.rawValue, to: statement, index: 4)
        bindText(record.powerSource.rawValue, to: statement, index: 5)
        bindOptionalBool(record.isChargerConnected, to: statement, index: 6)
        bindOptionalDouble(record.netPowerWatts, to: statement, index: 7)
        bindOptionalInt(record.voltageMillivolts, to: statement, index: 8)
        bindOptionalInt64(record.amperageMilliamps, to: statement, index: 9)
        bindOptionalInt(record.healthPercentage, to: statement, index: 10)
        bindOptionalDouble(record.degradationPercentage, to: statement, index: 11)
        bindOptionalInt(record.designCapacityMAh, to: statement, index: 12)
        bindOptionalInt(record.fullChargeCapacityMAh, to: statement, index: 13)
        bindOptionalInt(record.cycleCount, to: statement, index: 14)
        bindOptionalDouble(record.temperatureCelsius, to: statement, index: 15)
        bindOptionalText(record.batteryCondition, to: statement, index: 16)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            return .failure(.writeFailed(String(cString: sqlite3_errmsg(db))))
        }

        let inserted = sqlite3_changes(db) > 0
        return .success(inserted)
    }

    func fetchRecords(from startDate: Date?, to endDate: Date?) -> Result<[HistoricalBatteryRecord], BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        var clauses: [String] = []
        if startDate != nil { clauses.append("timestamp_ms >= ?") }
        if endDate != nil { clauses.append("timestamp_ms <= ?") }
        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")

        let sql = """
        SELECT
            id,
            timestamp_ms,
            event_type,
            percentage,
            charging_state,
            power_source,
            is_charger_connected,
            net_power_watts,
            voltage_mv,
            amperage_ma,
            health_percentage,
            degradation_percentage,
            design_capacity_mah,
            full_charge_capacity_mah,
            cycle_count,
            temperature_c,
            battery_condition
        FROM battery_history
        \(whereClause)
        ORDER BY timestamp_ms ASC, id ASC;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            return .failure(.readFailed(String(cString: sqlite3_errmsg(db))))
        }
        defer { sqlite3_finalize(statement) }

        var bindIndex: Int32 = 1
        if let startDate {
            sqlite3_bind_int64(statement, bindIndex, Int64((startDate.timeIntervalSince1970 * 1000.0).rounded()))
            bindIndex += 1
        }
        if let endDate {
            sqlite3_bind_int64(statement, bindIndex, Int64((endDate.timeIntervalSince1970 * 1000.0).rounded()))
        }

        var records: [HistoricalBatteryRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            records.append(decodeRow(statement))
        }

        return .success(records)
    }

    func latestRecord() -> Result<HistoricalBatteryRecord?, BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        do {
            return .success(try fetchLatestLocked(db: db))
        } catch let error as BatteryStorageError {
            return .failure(error)
        } catch {
            return .failure(.readFailed(error.localizedDescription))
        }
    }

    func recordCount() -> Result<Int, BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM battery_history;", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            return .failure(.readFailed(String(cString: sqlite3_errmsg(db))))
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else {
            return .failure(.readFailed(String(cString: sqlite3_errmsg(db))))
        }

        return .success(Int(sqlite3_column_int64(statement, 0)))
    }

    func pruneRecords(olderThan cutoffDate: Date) -> Result<Int, BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM battery_history WHERE timestamp_ms < ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            return .failure(.writeFailed(String(cString: sqlite3_errmsg(db))))
        }
        defer { sqlite3_finalize(statement) }

        let cutoffMs = Int64((cutoffDate.timeIntervalSince1970 * 1000.0).rounded())
        sqlite3_bind_int64(statement, 1, cutoffMs)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            return .failure(.writeFailed(String(cString: sqlite3_errmsg(db))))
        }

        return .success(Int(sqlite3_changes(db)))
    }

    func clearAllRecords() -> Result<Void, BatteryStorageError> {
        lock.lock()
        defer { lock.unlock() }

        guard let db else {
            return .failure(.openFailed("Database handle is closed."))
        }

        let hadRows = (try? countLocked(db: db)) ?? 0 > 0
        guard sqlite3_exec(db, "DELETE FROM battery_history;", nil, nil, nil) == SQLITE_OK else {
            return .failure(.writeFailed(String(cString: sqlite3_errmsg(db))))
        }

        if hadRows && fileURL != nil {
            sqlite3_exec(db, "VACUUM;", nil, nil, nil)
        }
        return .success(())
    }

    func databaseSizeBytes() -> Int64? {
        guard let fileURL else { return nil }
        let paths = [fileURL.path, fileURL.path + "-wal", fileURL.path + "-shm"]
        var total: Int64 = 0
        var found = false
        for path in paths {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
                found = true
            }
        }
        return found ? total : nil
    }

    private func countLocked(db: OpaquePointer) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM battery_history;", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw BatteryStorageError.readFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw BatteryStorageError.readFailed(String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func configureAndCreateSchema() throws {
        guard let db else {
            throw BatteryStorageError.openFailed("Database handle is closed.")
        }

        sqlite3_busy_timeout(db, 2_000)
        if fileURL != nil {
            sqlite3_exec(db, "PRAGMA journal_mode = WAL;", nil, nil, nil)
        }
        sqlite3_exec(db, "PRAGMA synchronous = NORMAL;", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA temp_store = MEMORY;", nil, nil, nil)

        let schemaSQL = """
        CREATE TABLE IF NOT EXISTS battery_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp_ms INTEGER NOT NULL,
            event_type TEXT NOT NULL,
            percentage INTEGER,
            charging_state TEXT NOT NULL,
            power_source TEXT NOT NULL,
            is_charger_connected INTEGER,
            net_power_watts REAL,
            voltage_mv INTEGER,
            amperage_ma INTEGER,
            health_percentage INTEGER,
            degradation_percentage REAL,
            design_capacity_mah INTEGER,
            full_charge_capacity_mah INTEGER,
            cycle_count INTEGER,
            temperature_c REAL,
            battery_condition TEXT,
            UNIQUE(timestamp_ms, event_type)
        );
        CREATE INDEX IF NOT EXISTS idx_battery_history_timestamp
            ON battery_history (timestamp_ms);
        """

        guard sqlite3_exec(db, schemaSQL, nil, nil, nil) == SQLITE_OK else {
            throw BatteryStorageError.schemaFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func fetchLatestLocked(db: OpaquePointer) throws -> HistoricalBatteryRecord? {
        let sql = """
        SELECT
            id,
            timestamp_ms,
            event_type,
            percentage,
            charging_state,
            power_source,
            is_charger_connected,
            net_power_watts,
            voltage_mv,
            amperage_ma,
            health_percentage,
            degradation_percentage,
            design_capacity_mah,
            full_charge_capacity_mah,
            cycle_count,
            temperature_c,
            battery_condition
        FROM battery_history
        ORDER BY timestamp_ms DESC, id DESC
        LIMIT 1;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw BatteryStorageError.readFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }

        return decodeRow(statement)
    }

    private func shouldSkipDuplicate(new: HistoricalBatteryRecord, previous: HistoricalBatteryRecord) -> Bool {
        if new.eventType == .sleep || new.eventType == .wake {
            return new.eventType == previous.eventType
                && abs(new.timestamp.timeIntervalSince(previous.timestamp)) < Self.duplicateWindowSeconds
        }

        let sameState = new.percentage == previous.percentage
            && new.chargingState == previous.chargingState
            && new.powerSource == previous.powerSource
            && new.healthPercentage == previous.healthPercentage
            && new.isChargerConnected == previous.isChargerConnected

        let samePower: Bool
        switch (new.netPowerWatts, previous.netPowerWatts) {
        case let (lhs?, rhs?):
            samePower = abs(lhs - rhs) < 0.05
        case (nil, nil):
            samePower = true
        default:
            samePower = false
        }

        if new.eventType == .powerStateChange && previous.eventType == .powerStateChange {
            return sameState && samePower
        }

        let timeDelta = abs(new.timestamp.timeIntervalSince(previous.timestamp))
        return timeDelta < Self.duplicateWindowSeconds && sameState && samePower
    }

    private func decodeRow(_ statement: OpaquePointer) -> HistoricalBatteryRecord {
        let id = sqlite3_column_int64(statement, 0)
        let timestampMs = sqlite3_column_int64(statement, 1)
        let timestamp = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
        let eventRaw = readText(statement, index: 2) ?? BatteryRecordEventType.sample.rawValue
        let eventType = BatteryRecordEventType(rawValue: eventRaw) ?? .sample
        let percentage = readOptionalInt(statement, index: 3)
        let stateRaw = readText(statement, index: 4) ?? ChargingState.unknown.rawValue
        let chargingState = ChargingState(rawValue: stateRaw) ?? .unknown
        let sourceRaw = readText(statement, index: 5) ?? PowerSourceType.unknown.rawValue
        let powerSource = PowerSourceType(rawValue: sourceRaw) ?? .unknown
        let isChargerConnected = readOptionalBool(statement, index: 6)
        let netPowerWatts = readOptionalDouble(statement, index: 7)
        let voltageMillivolts = readOptionalInt(statement, index: 8)
        let amperageMilliamps = readOptionalInt64(statement, index: 9)
        let healthPercentage = readOptionalInt(statement, index: 10)
        let degradationPercentage = readOptionalDouble(statement, index: 11)
        let designCapacityMAh = readOptionalInt(statement, index: 12)
        let fullChargeCapacityMAh = readOptionalInt(statement, index: 13)
        let cycleCount = readOptionalInt(statement, index: 14)
        let temperatureCelsius = readOptionalDouble(statement, index: 15)
        let batteryCondition = readText(statement, index: 16)

        return HistoricalBatteryRecord(
            id: id,
            timestamp: timestamp,
            eventType: eventType,
            percentage: percentage,
            chargingState: chargingState,
            powerSource: powerSource,
            isChargerConnected: isChargerConnected,
            netPowerWatts: netPowerWatts,
            voltageMillivolts: voltageMillivolts,
            amperageMilliamps: amperageMilliamps,
            healthPercentage: healthPercentage,
            degradationPercentage: degradationPercentage,
            designCapacityMAh: designCapacityMAh,
            fullChargeCapacityMAh: fullChargeCapacityMAh,
            cycleCount: cycleCount,
            temperatureCelsius: temperatureCelsius,
            batteryCondition: batteryCondition
        )
    }

    private func bindText(_ value: String, to statement: OpaquePointer, index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, Self.sqliteTransient)
    }

    private func bindOptionalText(_ value: String?, to statement: OpaquePointer, index: Int32) {
        if let value {
            bindText(value, to: statement, index: index)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalInt(_ value: Int?, to statement: OpaquePointer, index: Int32) {
        if let value {
            sqlite3_bind_int64(statement, index, Int64(value))
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalInt64(_ value: Int64?, to statement: OpaquePointer, index: Int32) {
        if let value {
            sqlite3_bind_int64(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalBool(_ value: Bool?, to statement: OpaquePointer, index: Int32) {
        if let value {
            sqlite3_bind_int(statement, index, value ? 1 : 0)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalDouble(_ value: Double?, to statement: OpaquePointer, index: Int32) {
        if let value {
            sqlite3_bind_double(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func readText(_ statement: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL,
              let cString = sqlite3_column_text(statement, index) else {
            return nil
        }
        return String(cString: cString)
    }

    private func readOptionalInt(_ statement: OpaquePointer, index: Int32) -> Int? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return Int(sqlite3_column_int64(statement, index))
    }

    private func readOptionalInt64(_ statement: OpaquePointer, index: Int32) -> Int64? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_int64(statement, index)
    }

    private func readOptionalBool(_ statement: OpaquePointer, index: Int32) -> Bool? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_int(statement, index) != 0
    }

    private func readOptionalDouble(_ statement: OpaquePointer, index: Int32) -> Double? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_double(statement, index)
    }
}
