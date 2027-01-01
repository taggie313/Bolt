import Foundation

/// Progress reported while flashing.
public struct UpdateProgress: Sendable {
    public let phase: Phase
    /// 0.0 ... 1.0, or nil for phases without meaningful progress.
    public let fraction: Double?

    public enum Phase: Sendable {
        case identifying
        case validating
        case erasing
        case writing(block: Int, of: Int)
        case finishing
        case done
    }
}

public struct DeviceIdentity: Sendable {
    /// The model string the unit reports, e.g. `iT32`.
    public let deviceID: String
    /// True when the unit answers the modern identify command, which also
    /// selects the modern block-command variant.
    public let speaksModernProtocol: Bool
    public let info: HIDDeviceInfo
}

public enum UpdateError: Error, LocalizedError {
    case deviceMismatch(expected: String, got: String)
    case notImplemented(generation: String, reason: String)
    case deviceRefused(command: UInt8)
    case experimentalAppRequired
    case experimentalMismatch(String, String)
    case unverifiedIT32Image
    case unverifiedSonyImage
    case invalidImage
    case noIdentity
    case corruptFirmware(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .deviceMismatch(let expected, let got):
            return "This firmware is for \(expected), but the connected unit is \(got)."
        case .notImplemented(let gen, let reason):
            return "\(gen) support is not implemented yet: \(reason)"
        case .deviceRefused(let c):
            return "The device rejected command 0x\(String(format: "%02x", c))."
        case .experimentalAppRequired:
            return "Experimental installs require consent and reporting in the Bolt app."
        case .experimentalMismatch(let model, let version):
            return "File rejected. Choose the exact Godox download for \(model) \(version)."
        case .unverifiedIT32Image:
            return "File rejected. Bolt requires an exact reviewed iT32 file (V1.16, V1.17 or V1.18)."
        case .unverifiedSonyImage:
            return "This file does not match the verified Godox iT30Pro S V1.07 download."
        case .invalidImage: return "Unexpected firmware size or missing checksum. Choose an official iT32 image."
        case .noIdentity:
            return "The device did not report a model identifier."
        case .corruptFirmware(let expected, let actual):
            return """
                This firmware file is corrupt and was not written. Its embedded \
                MD5 says \(expected) but the image hashes to \(actual) — \
                re-download it.
                """
        }
    }
}

/// One Godox updater generation. G1, G2 and G3 differ in transport and framing
/// but present the same three operations, so the UI is generation-agnostic.
public protocol Generation: Sendable {
    /// Short name shown in the UI, e.g. "G3".
    var name: String { get }
    /// A one-line description of what this generation covers.
    var summary: String { get }
    /// USB matches that indicate a device of this generation.
    var matches: [HIDMatch] { get }
    /// Device IDs known to belong to this generation, for offline display.
    var knownDevices: [String] { get }

    func identify(_ device: HIDDevice) throws -> DeviceIdentity
    func update(_ device: HIDDevice,
                identity: DeviceIdentity,
                firmware: FirmwareFile,
                progress: @escaping (UpdateProgress) -> Void) throws
}

public enum Generations {
    public static let all: [Generation] = [G3(), G2(), G1()]

    /// Every USB match across all generations, for a single discovery pass.
    public static var allMatches: [HIDMatch] { all.flatMap(\.matches) }

    public static func generation(for match: HIDMatch) -> Generation? {
        all.first { $0.matches.contains(match) }
    }
}
