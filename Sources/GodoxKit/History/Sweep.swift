import Foundation

/// Compares every device Bolt has seen against Godox's live firmware index.
///
/// This is the practical answer to devices not reporting their own version:
/// Bolt cannot ask a flash what it is running, but it does know what it last
/// wrote and which units exist, so it can watch the vendor's catalog on their
/// behalf and say when something new lands.
public struct SweepResult: Sendable {
    public enum Status: String, Sendable {
        /// Catalog is newer than what Bolt last wrote.
        case updateAvailable
        /// Catalog matches what Bolt last wrote.
        case upToDate
        /// Bolt has seen the device but never flashed it, so there is no
        /// baseline to compare against. Reported, never guessed at.
        case unknownBaseline
        /// Godox does not list this device.
        case notInCatalog
    }

    public let record: DeviceRecord
    public let entry: CatalogEntry?
    public let status: Status

    public var latestVersion: String? { entry?.version }
    public var downloadURL: URL?
}

public enum Sweep {
    /// Runs a sweep against a fetched catalog.
    public static func run(catalog: Catalog,
                           records: [DeviceRecord] = DeviceHistory.load()) -> [SweepResult] {
        records.map { record in
            guard let entry = catalog.entry(forDeviceID: record.deviceID) else {
                return SweepResult(record: record, entry: nil,
                                   status: .notInCatalog, downloadURL: nil)
            }
            let url = catalog.downloadURL(for: entry)
            guard let known = record.knownVersion, known.isParsable else {
                return SweepResult(record: record, entry: entry,
                                   status: .unknownBaseline, downloadURL: url)
            }
            let latest = FirmwareVersion(entry.version)
            guard latest.isParsable else {
                return SweepResult(record: record, entry: entry,
                                   status: .unknownBaseline, downloadURL: url)
            }
            return SweepResult(record: record, entry: entry,
                               status: known < latest ? .updateAvailable : .upToDate,
                               downloadURL: url)
        }
        .sorted { $0.record.deviceID < $1.record.deviceID }
    }

    /// Fetches the live catalog and sweeps against it.
    public static func run() async throws -> [SweepResult] {
        try await run(catalog: Catalog.fetch())
    }
}
