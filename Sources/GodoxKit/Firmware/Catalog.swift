import Foundation

/// Which of the two text variants Godox ships in its catalog to display.
///
/// The stock updater hardcodes Chinese first and makes you change it by hand.
/// We follow the system language instead: Chinese only if the user's preferred
/// languages actually ask for it, English otherwise.
public enum CatalogLanguage: String, Sendable {
    case chinese = "language1"
    case english = "language2"

    /// Resolved from the user's preferred languages at first use.
    public static let system: CatalogLanguage = {
        for tag in Locale.preferredLanguages {
            let code = Locale(identifier: tag).language.languageCode?.identifier
            if code == "zh" { return .chinese }
            if code != nil { return .english }
        }
        return .english
    }()
}

public struct CatalogEntry: Sendable, Identifiable {
    public let deviceID: String
    public let version: String
    public let releaseDate: String
    /// Filename relative to the catalog's base URL — usually a `.zip`.
    public let firmwarePath: String
    public let updateNotes: String
    public let remark: String
    public let category: String

    public var id: String { deviceID }
}

/// The live firmware index Godox publishes for the G3 generation.
public struct Catalog: Sendable {
    public static let g3URL = URL(string: "https://www.godox.com/Downloads/G3_firmwares.json")!
    private static let host = URL(string: "https://www.godox.com")!

    public let baseURL: String
    public let entries: [CatalogEntry]

    public func entry(forDeviceID id: String) -> CatalogEntry? {
        entries.first { $0.deviceID.compare(id, options: .caseInsensitive) == .orderedSame }
    }

    /// Absolute download URL for an entry.
    public func downloadURL(for entry: CatalogEntry) -> URL {
        let base = baseURL.hasPrefix("/") ? baseURL : "/" + baseURL
        return Catalog.host.appendingPathComponent(base).appendingPathComponent(entry.firmwarePath)
    }

    public static func fetch(language: CatalogLanguage = .system,
                            from url: URL = Catalog.g3URL) async throws -> Catalog {
        let (data, response) = try await URLSession.shared.data(from: url)
        try checkResponse(response)
        return try parse(data, language: language)
    }

    public static func parse(_ data: Data, language: CatalogLanguage = .system) throws -> Catalog {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let base = root["base_url"] as? String ?? "/Downloads/G3_V2.0_bins"
        let raw = root["Firmwares"] as? [[String: Any]] ?? []

        // Godox stores both languages side by side; pick ours, fall back to the other.
        func localized(_ node: Any?) -> String {
            guard let dict = node as? [String: Any] else { return "" }
            let mine = dict[language.rawValue] as? String
            let other = dict[language == .chinese ? "language2" : "language1"] as? String
            return (mine?.isEmpty == false ? mine : other) ?? ""
        }

        let entries: [CatalogEntry] = raw.compactMap { item in
            guard let id = item["device_id"] as? String else { return nil }
            return CatalogEntry(
                deviceID: id,
                version: item["version"] as? String ?? "",
                releaseDate: item["release_date"] as? String ?? "",
                firmwarePath: item["firmware_url"] as? String ?? "",
                updateNotes: localized(item["update_contents"]),
                remark: localized(item["remark"]),
                category: localized(item["category2"])
            )
        }
        return Catalog(baseURL: base, entries: entries)
    }
}

extension CatalogEntry {
    /// Godox publishes dates as `2026/4/10`; render them in the user's format.
    public var formattedReleaseDate: String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy/M/d"
        parser.locale = Locale(identifier: "en_US_POSIX")
        guard let date = parser.date(from: releaseDate) else { return releaseDate }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .none
        return out.string(from: date)
    }
}

private func checkResponse(_ response: URLResponse) throws {
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
          http.url?.scheme == "https", http.url?.host == "www.godox.com"
    else { throw URLError(.badServerResponse) }
}

public enum FirmwareDownloader {
    public enum DownloadError: Error, LocalizedError {
        case unzipFailed
        case noFirmwareInArchive
        public var errorDescription: String? {
            switch self {
            case .unzipFailed: return "The downloaded archive could not be expanded."
            case .noFirmwareInArchive: return "Expected exactly one .bin file in the archive."
            }
        }
    }

    /// Downloads a catalog entry's `.zip`, expands it, and parses the `.bin` inside.
    /// Godox only ships firmware zipped, so the stock workflow is download →
    /// reveal in Finder → unzip → browse. This collapses that into one step.
    public static func fetch(_ url: URL) async throws -> (FirmwareFile, URL, URL?) {
        let (tmp, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try checkResponse(response)
        return try unpack(tmp)
    }

    // Stream into fixed filenames. Never let archive paths or symlinks reach disk.
    static func unpack(_ zip: URL) throws -> (FirmwareFile, URL, URL?) {
        func read(_ arguments: [String], limit: Int) throws -> Data {
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = arguments
            unzip.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            unzip.standardOutput = pipe
            try unzip.run()
            defer {
                pipe.fileHandleForReading.closeFile()
                if unzip.isRunning { unzip.terminate() }
                unzip.waitUntilExit()
            }
            var data = Data()
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
                guard data.count + chunk.count <= limit else { throw DownloadError.unzipFailed }
                data.append(chunk)
            }
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { throw DownloadError.unzipFailed }
            return data
        }

        let listing = try read(["-Z1", zip.path], limit: 256 * 1024)
        let names = String(decoding: listing, as: UTF8.self).lowercased().split(whereSeparator: { $0.isNewline })
        guard names.filter({ $0.hasSuffix(".bin") }).count == 1 else { throw DownloadError.noFirmwareInArchive }
        let data = try read(["-p", "-C", zip.path, "*.bin"], limit: 16 * 1024 * 1024)
        let firmware = try FirmwareFile(data: data)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("bolt-fw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        let bin = work.appendingPathComponent("firmware.bin")
        try data.write(to: bin)
        var pdf: URL?
        if names.filter({ $0.hasSuffix(".pdf") }).count == 1,
           let bytes = try? read(["-p", "-C", zip.path, "*.pdf"], limit: 32 * 1024 * 1024) {
            let url = work.appendingPathComponent("instructions.pdf")
            try bytes.write(to: url)
            pdf = url
        }
        return (firmware, bin, pdf)
    }
}
