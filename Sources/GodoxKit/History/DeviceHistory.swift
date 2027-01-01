import Foundation

/// What Bolt knows about one physical unit.
public struct DeviceRecord: Codable, Sendable, Identifiable {
    public var serialNumber: String
    public var deviceID: String
    public var firstSeen: Date
    public var lastSeen: Date
    public var lastFlashedVersion: String?
    public var lastFlashedAt: Date?

    public var id: String { "\(deviceID)#\(serialNumber)" }

    public var hasSerial: Bool { !serialNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // A delayed result can confirm only this exact transfer. Manual edits revoke it.
    public internal(set) var reportID: UUID?

    func acceptsReport(_ id: UUID) -> Bool {
        hasSerial && reportID == id && confirmedVersion == nil && transferUnfinished != true && restartFailed != true
    }

    public mutating func beginTransfer() {
        reportID = nil
        confirmedVersion = nil
        restartFailed = false
        transferUnfinished = true
    }

    public var confirmedVersion: String?
    public var restartFailed: Bool?
    public var transferUnfinished: Bool?

    public static func normalize(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard value.range(of: #"^V?[0-9]{1,4}(?:\.[0-9]{1,4}){1,3}$"#, options: .regularExpression) != nil else { return nil }
        return value.hasPrefix("V") ? value : "V" + value
    }

    public var knownVersion: FirmwareVersion? {
        confirmedVersion.map(FirmwareVersion.init)
    }
}

/// A JSON-backed record of every device Bolt has seen or flashed.
public enum DeviceHistory {
    private static let lock = NSLock()

    public static var storeURL: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Bolt", isDirectory: true)
                   .appendingPathComponent("devices.json")
    }

    public static func load() -> [DeviceRecord] {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> [DeviceRecord] {
        guard let data = try? Data(contentsOf: storeURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([DeviceRecord].self, from: data)) ?? []
    }

    @discardableResult private static func saveUnlocked(_ records: [DeviceRecord]) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(records.sorted { $0.id < $1.id }) else { return false }
        try? FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try data.write(to: storeURL, options: .atomic)
            return true
        } catch { return false }
    }

    @discardableResult
    public static func confirm(id: String, version: String?, restartFailed: Bool = false, startingTransfer: Bool = false, matchingReport: UUID? = nil) -> DeviceRecord? {
        lock.lock(); defer { lock.unlock() }
        var records = loadUnlocked()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return nil }
        if let matchingReport, !records[index].acceptsReport(matchingReport) { return nil }
        records[index].reportID = nil
        let normalized = version.flatMap(DeviceRecord.normalize)
        guard version == nil || (normalized != nil && !restartFailed) else { return nil }
        records[index].confirmedVersion = normalized
        records[index].restartFailed = restartFailed
        records[index].transferUnfinished = false
        if startingTransfer { records[index].beginTransfer() }
        return saveUnlocked(records) ? records[index] : nil
    }

    /// Key on serial *and* model — a serial is only unique within a product.
    private static func matches(_ r: DeviceRecord, _ identity: DeviceIdentity) -> Bool {
        r.serialNumber == identity.info.serialNumber && r.deviceID == identity.deviceID
    }

    @discardableResult
    public static func recordSeen(_ identity: DeviceIdentity, at date: Date = Date()) -> DeviceRecord {
        lock.lock(); defer { lock.unlock() }
        var records = loadUnlocked()
        if let i = records.firstIndex(where: { matches($0, identity) }) {
            if !records[i].hasSerial {
                records[i].confirmedVersion = nil
                records[i].lastFlashedVersion = nil
                records[i].lastFlashedAt = nil
                records[i].transferUnfinished = nil
                records[i].restartFailed = nil
            }
            records[i].lastSeen = date
            saveUnlocked(records)
            return records[i]
        }
        let record = DeviceRecord(
            serialNumber: identity.info.serialNumber,
            deviceID: identity.deviceID,
            firstSeen: date, lastSeen: date,
            lastFlashedVersion: nil, lastFlashedAt: nil)
        records.append(record)
        saveUnlocked(records)
        return record
    }

    @discardableResult
    public static func recordFlash(_ identity: DeviceIdentity,
                                   firmware: FirmwareFile, reportID: UUID? = nil,
                                   at date: Date = Date()) -> DeviceRecord {
        lock.lock(); defer { lock.unlock() }
        var records = loadUnlocked()
        if let i = records.firstIndex(where: { matches($0, identity) }) {
            records[i].lastSeen = date
            records[i].confirmedVersion = nil
            records[i].restartFailed = nil
            records[i].transferUnfinished = nil
            records[i].reportID = reportID
            records[i].lastFlashedVersion = firmware.version
            records[i].lastFlashedAt = date
            saveUnlocked(records)
            return records[i]
        }
        let record = DeviceRecord(
            serialNumber: identity.info.serialNumber,
            deviceID: identity.deviceID,
            firstSeen: date, lastSeen: date,
            lastFlashedVersion: firmware.version, lastFlashedAt: date)
        records.append(record)
        saveUnlocked(records)
        return record
    }

    public static func record(for identity: DeviceIdentity) -> DeviceRecord? {
        load().first { matches($0, identity) }
    }

    public static func forget(serialNumber: String) {
        lock.lock(); defer { lock.unlock() }
        saveUnlocked(loadUnlocked().filter { $0.serialNumber != serialNumber })
    }
}
