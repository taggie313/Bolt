import Foundation
import CryptoKit

/// A local library of firmware `.bin` files.
///
/// Godox keeps only the current and one prior version on its server — probing
/// shows everything older returns 404. So the archive has a second purpose
/// beyond caching: every version Bolt downloads is kept, and over time this
/// accumulates the history Godox discards. It is also the source of truth for
/// version fingerprinting.
public struct FirmwareArchive {
    public let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.directory = base.appendingPathComponent("Bolt/firmware", isDirectory: true)
        }
    }

    /// Stores a firmware file, keyed on the model(s) and version so re-downloads
    /// dedupe. Returns the stored URL.
    @discardableResult
    public func store(_ data: Data, as file: FirmwareFile) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(file.deviceID)_\(file.version).bin"
            .replacingOccurrences(of: "/", with: "_")
        let url = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try data.write(to: url, options: .atomic)
        }
        return url
    }

    /// Stores a firmware instructions PDF, keyed like the .bin so the newest
    /// version's PDF (which holds the fullest changelog) can be found later.
    @discardableResult
    public func storePDF(_ data: Data, forDeviceID deviceID: String, version: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(deviceID)_\(version).pdf".replacingOccurrences(of: "/", with: "_")
        let url = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
        return url
    }

    /// The changelog PDF for the newest archived version of `deviceID`, if any.
    public func changelogPDF(forDeviceID deviceID: String) -> URL? {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        // Names are "<device>_<version>.pdf"; pick the highest version whose
        // device field applies to the request.
        func parse(_ u: URL) -> (String, FirmwareVersion)? {
            let base = u.deletingPathExtension().lastPathComponent
            guard let us = base.range(of: "_", options: .backwards) else { return nil }
            return (String(base[..<us.lowerBound]), FirmwareVersion(String(base[us.upperBound...])))
        }
        return pdfs
            .compactMap { u -> (URL, FirmwareVersion)? in
                guard let (dev, ver) = parse(u),
                      dev.localizedCaseInsensitiveContains(deviceID)
                        || deviceID.localizedCaseInsensitiveContains(dev) else { return nil }
                return (u, ver)
            }
            .max { $0.1 < $1.1 }?.0
    }

    /// Every parseable firmware file in the archive.
    public func entries() -> [FirmwareFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension.lowercased() == "bin" }
            .compactMap { try? FirmwareFile(contentsOf: $0) }
            .sorted { ($0.deviceID, $0.version) < ($1.deviceID, $1.version) }
    }

    /// Firmware in the archive that applies to `deviceID`, newest first.
    public func versions(forDeviceID deviceID: String) -> [FirmwareFile] {
        entries()
            .filter { $0.matches(deviceID: deviceID) }
            .sorted { FirmwareVersion($0.version) > FirmwareVersion($1.version) }
    }
}

/// Identifies which known firmware version a raw flash dump contains.
///
/// The flash application region holds `[image][embedded MD5][0xFF padding]`, so
/// a dump read over SWD can be matched byte-for-byte against the archive — no
/// need to trust anything the device says about itself. USB alone cannot read
/// the flash back, so this is the SWD path's payoff.
public enum FirmwareFingerprint {
    /// The iT32/F405-class application base, from PROTOCOL.md. A full-flash dump
    /// starts at 0x08000000, so the app sits 0xC000 in; an app-only dump sits at 0.
    public static let appOffsets = [0x0000C000, 0x00000000]

    public struct Match: Sendable {
        public let deviceID: String
        public let version: String
        public let name: String
        public let appOffset: Int
    }

    /// Matches a flash dump against the archive. Tries the known app offsets and
    /// compares the flashed payload (image + embedded MD5) byte-for-byte.
    public static func identify(dump: Data,
                                archive: FirmwareArchive) -> Match? {
        let entries = archive.entries()
        for offset in appOffsets {
            for fw in entries {
                let n = fw.payload.count
                guard offset + n <= dump.count else { continue }
                let region = dump.subdata(in: offset ..< offset + n)
                if region == fw.payload {
                    return Match(deviceID: fw.deviceID, version: fw.version,
                                 name: fw.name, appOffset: offset)
                }
            }
        }
        return nil
    }

    /// A compact per-version fingerprint for display: the embedded image MD5.
    public static func fingerprint(of fw: FirmwareFile) -> String {
        Data(fw.payload.suffix(16)).map { String(format: "%02x", $0) }.joined()
    }
}
