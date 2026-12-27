import Foundation

/// Godox IAP command bytes.
///
/// Recovered from `MainTask::UpdateProcess_V1` in the stock G3 updater and
/// then **confirmed against a live capture** of that updater flashing an iT32
/// (see `Tools/trace_stock.py`).
public enum Command: UInt8, Sendable {
    /// Host → device: report your model identifier.
    case readDeviceID = 0xA0
    /// Device → host: model identifier, ASCII, in the payload.
    case deviceIDReply = 0xA1

    /// Host → device: first of the two init frames.
    case beginUpdate = 0x00
    /// Host → device: second init frame.
    ///
    /// - Important: despite looking like a "commit", this is observed **before**
    ///   any firmware data, not after it. The captured order is
    ///   zero-frame → `0x00` → `0x02` → block loop.
    case startTransfer = 0x02

    /// Block header, modern ("V2.0") devices — any unit that answers `0xA0`.
    ///
    ///     report[3...6]  block index,     uint32 big-endian
    ///     report[7...10] block byte-sum,  uint32 big-endian
    case blockModern = 0x08

    /// Block header, legacy devices. Address occupies report bytes 4...7, and
    /// past 256 blocks the high nibble of the command byte carries address
    /// bits 8...11. Not yet confirmed against hardware.
    case blockLegacy = 0x04
}
