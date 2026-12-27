import Foundation

/// What Bolt knows about one physical unit.
///
/// Godox devices do not report their installed firmware version (see
/// PROTOCOL.md), so the only baseline available is what Bolt itself last
/// wrote. A device flashed with Godox's own tool, or never flashed here, has
/// an unknown installed version — which the sweep reports honestly rather than
/// guessing.
public struct DeviceRecord: Codable, Sendable, Identifiable {
    public var serialNumber: String
    public var deviceID: String
    public var firstSeen: Date
    public var lastSeen: Date
    public var lastFlashedVersion: String?
    public var lastFlashedAt: Date?

    public var id: String { "\(deviceID)#\(serialNumber)" }

    /// The version Bolt last wrote, if any.
    public var knownVersion: FirmwareVersion? {
        lastFlashedVersion.map(FirmwareVersion.init)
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

    private static func saveUnlocked(_ records: [DeviceRecord]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(records.sorted { $0.id < $1.id }) else { return }
        try? FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: storeURL, options: .atomic)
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
                                   firmware: FirmwareFile,
                                   at date: Date = Date()) -> DeviceRecord {
        lock.lock(); defer { lock.unlock() }
        var records = loadUnlocked()
        if let i = records.firstIndex(where: { matches($0, identity) }) {
            records[i].lastSeen = date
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
