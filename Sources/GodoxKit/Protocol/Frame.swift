import Foundation

/// A single 64-byte Godox HID report.
///
/// Command frames are structured:
///
///     [0]      0xAA          header
///     [1]      0x55          header
///     [2]      command
///     [3..59]  payload
///     [60..63] uint32 big-endian checksum = plain byte-sum of bytes 0...59
///
/// Bulk firmware data frames are *unstructured*: all 64 bytes are raw image
/// bytes with no header and no checksum. The device knows how many to expect
/// from the preceding block command.
public struct Frame {
    public static let size = 64
    /// Last payload index; bytes 60...63 hold the checksum.
    public static let payloadRange = 3..<60

    public private(set) var bytes: [UInt8]

    public init(raw: [UInt8]) {
        precondition(raw.count == Frame.size, "a Godox frame is exactly 64 bytes")
        self.bytes = raw
    }

    /// Builds a checksummed command frame.
    public init(command: Command, payload: [UInt8] = [], at offset: Int = 0) {
        var b = [UInt8](repeating: 0, count: Frame.size)
        b[0] = 0xAA
        b[1] = 0x55
        b[2] = command.rawValue
        for (i, v) in payload.enumerated() {
            let idx = Frame.payloadRange.lowerBound + offset + i
            guard idx < Frame.payloadRange.upperBound else { break }
            b[idx] = v
        }
        self.bytes = b
        self.seal()
    }

    /// Builds a raw (unframed) bulk-data frame, right-padded with `pad`.
    public init(data: ArraySlice<UInt8>, pad: UInt8 = 0xFF) {
        var b = [UInt8](repeating: pad, count: Frame.size)
        for (i, v) in data.enumerated() where i < Frame.size { b[i] = v }
        self.bytes = b
    }

    // MARK: - Checksum

    /// Plain byte-sum of bytes 0...59, wrapping at 32 bits.
    public static func checksum(_ b: [UInt8]) -> UInt32 {
        var sum: UInt32 = 0
        for i in 0...59 { sum &+= UInt32(b[i]) }
        return sum
    }

    /// Recomputes and writes the trailing big-endian checksum.
    public mutating func seal() {
        let sum = Frame.checksum(bytes)
        bytes[60] = UInt8((sum >> 24) & 0xFF)
        bytes[61] = UInt8((sum >> 16) & 0xFF)
        bytes[62] = UInt8((sum >> 8) & 0xFF)
        bytes[63] = UInt8(sum & 0xFF)
    }

    public var storedChecksum: UInt32 {
        (UInt32(bytes[60]) << 24) | (UInt32(bytes[61]) << 16)
            | (UInt32(bytes[62]) << 8) | UInt32(bytes[63])
    }

    public var isChecksumValid: Bool { Frame.checksum(bytes) == storedChecksum }

    /// True when the frame carries the `AA 55` command header.
    public var hasCommandHeader: Bool { bytes[0] == 0xAA && bytes[1] == 0x55 }

    public var command: Command? { Command(rawValue: bytes[2]) }
    public var rawCommand: UInt8 { bytes[2] }
    public var payload: ArraySlice<UInt8> { bytes[Frame.payloadRange] }
    public var data: Data { Data(bytes) }

    /// A well-formed reply that is not a device-ID reply.
    ///
    /// `MainTask::timerEvent` validates header and checksum, treats `0xA1` as
    /// the identify reply, and marks **every other** valid frame as an
    /// acknowledgement — it never inspects the command byte further.
    public var isAcknowledgement: Bool {
        hasCommandHeader && isChecksumValid && rawCommand != Command.deviceIDReply.rawValue
    }

    /// Payload decoded as a NUL-terminated ASCII string — how device IDs arrive.
    public var payloadString: String {
        let chars = payload.prefix { $0 != 0 }
        return String(decoding: chars, as: UTF8.self)
    }

    public var hexDump: String {
        stride(from: 0, to: Frame.size, by: 16).map { row in
            bytes[row..<min(row + 16, Frame.size)]
                .map { String(format: "%02x", $0) }.joined(separator: " ")
        }.joined(separator: "\n")
    }
}
