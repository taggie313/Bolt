import Foundation

/// G1 — Godox G1 Launcher V0.4 (2019), Windows-only upstream.
///
/// Not yet implemented; same blocker as `G2`. This generation covers the
/// oldest supported gear, some of which updates through a USB-to-serial
/// adapter rather than native USB, so the transport itself is unconfirmed.
public struct G1: Generation {
    public init() {}

    public let name = "G1"
    public let summary = "V860II, TT685, X1T/X1R, AD360II, AD600/M — no macOS tool exists"

    public var matches: [HIDMatch] { [] }

    public var knownDevices: [String] {
        ["V860IIC","V860IIN","V860IIS","V860IIF","V860IIO",
         "TT685C","TT685N","TT685S","TT685F","TT685O",
         "X1T-C","X1R-C","X1T-N","X1R-N","X1T-S","X1R-S",
         "AD360II-C","AD360II-N","AD600","AD600M"]
    }

    public func identify(_ device: HIDDevice) throws -> DeviceIdentity {
        throw UpdateError.notImplemented(generation: "G1",
                                         reason: "no G1 device has been probed yet")
    }

    public func update(_ device: HIDDevice, identity: DeviceIdentity,
                       firmware: FirmwareFile,
                       progress: @escaping (UpdateProgress) -> Void) throws {
        throw UpdateError.notImplemented(generation: "G1",
                                         reason: "no G1 device has been probed yet")
    }
}
