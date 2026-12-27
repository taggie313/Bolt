import Foundation

/// G2 — Godox G2 Launcher V0.1 (2017), Windows-only upstream.
///
/// Not yet implemented. The vendor tool ships as a Setup Factory installer
/// whose payload uses Indigo Rose's proprietary container (magic `e0e1…e7`),
/// so the reference binary could not be unpacked with standard tooling.
/// The remaining routes are a USB capture from real hardware, or unpacking the
/// installer under Windows/Wine.
public struct G2: Generation {
    public init() {}

    public let name = "G2"
    public let summary = "AD600Pro, AD200, TT350, V350, XPro, X1TF/X1TO — no macOS tool exists"

    /// Unknown until a G2 device is enumerated. Godox reuses the STMicro VID
    /// across generations, so a distinct PID is the likely discriminator.
    public var matches: [HIDMatch] { [] }

    public var knownDevices: [String] {
        ["AD600Pro","AD200",
         "X1TF","X1TO",
         "TT350C","TT350N","TT350S","TT350F","TT350O",
         "V350C","V350N","V350S","V350F","V350O",
         "XproC","XproN","XproS","XproF","XproO"]
    }

    public func identify(_ device: HIDDevice) throws -> DeviceIdentity {
        throw UpdateError.notImplemented(generation: "G2",
                                         reason: "no G2 device has been probed yet")
    }

    public func update(_ device: HIDDevice, identity: DeviceIdentity,
                       firmware: FirmwareFile,
                       progress: @escaping (UpdateProgress) -> Void) throws {
        throw UpdateError.notImplemented(generation: "G2",
                                         reason: "no G2 device has been probed yet")
    }
}
