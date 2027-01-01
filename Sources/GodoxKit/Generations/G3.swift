import Foundation

/// G3 — the current Godox updater generation (2025, `Godox V2.0.app`).
///
/// Transport: USB HID, vendor usage page 0xFF00, 64-byte In/Out reports, no
/// report IDs. Every device enumerates as `Godox_IAP` on the STMicro VID.
///
/// Covers the ~69 modern devices: V1/V100/V860III, AD100–AD1200 Pro,
/// iT32/iT30Pro, X2T/XProII/X3, Lux, WMicS1.
public struct G3: Generation {
    public init() {}

    public let name = "G3"
    public let summary = "Modern USB-HID devices — V1, V860III, AD-series Pro, iT32, X2T/XProII/X3"

    public var matches: [HIDMatch] { [HIDMatch(vendorID: 0x0483, productID: 0x572B)] }

    public var knownDevices: [String] {
        ["V1C","V1F","V1N","V1O","V1P","V1S","V1midC","V1midN","V1midS","V1midF","V1midO",
         "V100C","V100F","V100N","V100O","V100S",
         "V480C","V480F","V480N","V480O","V480S",
         "V860IIIC","V860IIIF","V860IIIN","V860IIIO","V860IIIS",
         "AD100Pro","AD200Pro","AD200ProII","AD200Pro_A","AD300Pro","AD400Pro",
         "AD600ProII","AD1200Pro","P2400","Lux_Master",
         "iT32","iT32R","iT30ProL","iT30ProC","iT30ProF","iT30ProN","iT30ProO","iT30ProS",
         "X1RC","X1RN","X1RS","X2TC","X2TF","X2TN","X2TO","X2TP","X2TS",
         "X3C","X3F","X3L","X3N","X3O","X3S",
         "XProIIC","XProIIF","XProIIL","XProIIN","XProIIO","XProIIS","XProP",
         "XR","XRS","WMicS1_RX","WMicS1_TX"]
    }

    // MARK: - Identify

    /// Sends the identify command and waits for the model string.
    /// Verified against real hardware: `AA 55 A0 …` → `AA 55 A1 "iT32"`.
    public func identify(_ device: HIDDevice) throws -> DeviceIdentity {
        device.drain()
        // The stock tool sends this one twice; matching it makes slow units
        // answer more reliably.
        try device.write(Frame(command: .readDeviceID), duplicate: true)

        let reply = try device.read(command: .deviceIDReply, timeout: 2.0)
        let id = reply.payloadString
        guard reply.isChecksumValid, !id.isEmpty else { throw UpdateError.noIdentity }

        return DeviceIdentity(deviceID: id, speaksModernProtocol: true, info: device.info)
    }

    // MARK: - Update
    public func validate(_ device: HIDDevice, identity: DeviceIdentity, firmware: FirmwareFile, experimental: Bool) throws {
        guard identity.speaksModernProtocol, identity.info.locationID == device.info.locationID,
              identity.info.serialNumber == device.info.serialNumber else { throw UpdateError.noIdentity }
        try firmware.validateForWrite(to: identity.deviceID, allowExperimental: experimental)
    }


    /// Frames the update would send, in order. `perform` writes them; a dry run
    /// returns them for inspection without touching the device.
    public func plan(for firmware: FirmwareFile) -> [Frame] {
        var frames: [Frame] = []

        // The stock updater reuses ONE 64-byte buffer for every frame. Bulk
        // frames overwrite all of it; command frames overwrite only the header
        // and leave the rest holding stale firmware bytes — which the checksum
        // then covers. Modelling that keeps us byte-identical to the vendor
        // tool rather than merely self-consistent.
        var buffer = [UInt8](repeating: 0, count: Frame.size)

        func emit(_ frame: Frame) {
            frames.append(frame)
            buffer = frame.bytes
        }

        func emitCommand(_ command: Command, payload: [UInt8] = []) {
            buffer[0] = 0xAA
            buffer[1] = 0x55
            buffer[2] = command.rawValue
            for (i, v) in payload.enumerated() where 3 + i < 60 { buffer[3 + i] = v }
            var frame = Frame(raw: buffer)
            frame.seal()
            emit(frame)
        }

        // Confirmed opening sequence: 64 zero bytes, then the two init
        // commands. No block count is announced anywhere.
        emit(Frame(raw: [UInt8](repeating: 0, count: Frame.size)))
        emitCommand(.beginUpdate)
        emitCommand(.startTransfer)

        for index in 0..<firmware.blockCount {
            let block = firmware.block(index)
            emitCommand(.blockModern, payload: blockHeaderPayload(index: index, block: block))
            for chunk in stride(from: 0, to: 1024, by: Frame.size) {
                emit(Frame(data: block[chunk..<chunk + Frame.size]))
            }
        }

        // The final block acknowledgement completes the transfer.
        return frames
    }

    /// Builds the per-block header frame. Confirmed against a live capture:
    ///
    ///     report[3...6]  block index    uint32 big-endian
    ///     report[7...10] block byte-sum uint32 big-endian
    ///
    /// - Note: in the stock updater the remaining payload bytes hold stale
    ///   contents of the shared frame buffer (leftover firmware data from the
    ///   previous bulk frame) and the checksum covers them. `plan(for:)`
    ///   reproduces that buffer reuse, so our frames match the vendor tool
    ///   exactly rather than merely being self-consistent.
    public func blockHeaderPayload(index: Int, block: [UInt8]) -> [UInt8] {
        var sum: UInt32 = 0
        for b in block { sum &+= UInt32(b) }

        let idx = UInt32(index)
        return [
            UInt8((idx >> 24) & 0xFF), UInt8((idx >> 16) & 0xFF),
            UInt8((idx >> 8) & 0xFF),  UInt8(idx & 0xFF),
            UInt8((sum >> 24) & 0xFF), UInt8((sum >> 16) & 0xFF),
            UInt8((sum >> 8) & 0xFF),  UInt8(sum & 0xFF),
        ]
    }

    /// Performs a firmware update.
    ///
    /// The full sequence, recovered from `UpdateProcess_V1`'s 11-state machine
    /// and confirmed against a live capture of the stock updater:
    ///
    /// 1. 64 zero bytes, then a short settle delay
    /// 2. `0x00`, wait for acknowledgement
    /// 3. `0x02`, wait for acknowledgement
    /// 4. per 1 KB block: header `0x08` + 16 raw 64-byte frames, wait for ack
    /// 5. nothing — the device finalises on its own once the last block is
    ///    acknowledged. There is no terminating command; the stock tool simply
    ///    closes the file and reports success.
    ///
    /// Every command frame is sent **once**. Duplicating them corrupts the image.
    public func update(_ device: HIDDevice,
                       identity: DeviceIdentity,
                       firmware: FirmwareFile,
                       progress: @escaping (UpdateProgress) -> Void) throws {
        try update(device, identity: identity, firmware: firmware, experimental: false, progress: progress)
    }

    public func update(_ device: HIDDevice, identity: DeviceIdentity, firmware: FirmwareFile,
                       experimental: Bool, progress: @escaping (UpdateProgress) -> Void) throws {
        progress(UpdateProgress(phase: .validating, fraction: nil))
        try validate(device, identity: identity, firmware: firmware, experimental: experimental)

        /// The stock tool gives up after ~5000 timer ticks.
        let ackTimeout: TimeInterval = 5.0

        func awaitAck(after command: UInt8) throws {
            let deadline = Date().addingTimeInterval(ackTimeout)
            while true {
                guard deadline.timeIntervalSinceNow > 0 else {
                    throw UpdateError.deviceRefused(command: command)
                }
                let frame = try device.read(timeout: deadline.timeIntervalSinceNow)
                if frame.isAcknowledgement { return }
            }
        }

        // Reuse one buffer exactly as the vendor tool does: command frames
        // overwrite only the header, leaving stale bytes the checksum covers.
        var buffer = [UInt8](repeating: 0, count: Frame.size)

        func send(_ command: Command, payload: [UInt8] = []) throws {
            buffer[0] = 0xAA
            buffer[1] = 0x55
            buffer[2] = command.rawValue
            for (i, v) in payload.enumerated() where 3 + i < 60 { buffer[3 + i] = v }
            var frame = Frame(raw: buffer)
            frame.seal()
            try device.write(frame)
            buffer = frame.bytes
        }

        func sendBulk(_ slice: ArraySlice<UInt8>) throws {
            let frame = Frame(data: slice)
            try device.writeBulk(frame)
            buffer = frame.bytes
        }

        device.drain()

        progress(UpdateProgress(phase: .erasing, fraction: 0))
        try device.write(Frame(raw: buffer))            // 64 zero bytes
        Thread.sleep(forTimeInterval: 0.05)             // the tool's ~10-tick settle

        try send(.beginUpdate)
        try awaitAck(after: Command.beginUpdate.rawValue)

        try send(.startTransfer)
        try awaitAck(after: Command.startTransfer.rawValue)

        let total = firmware.blockCount
        for index in 0..<total {
            let block = firmware.block(index)
            try send(.blockModern, payload: blockHeaderPayload(index: index, block: block))
            for chunk in stride(from: 0, to: 1024, by: Frame.size) {
                try sendBulk(block[chunk..<chunk + Frame.size])
            }
            try awaitAck(after: Command.blockModern.rawValue)
            progress(UpdateProgress(phase: .writing(block: index + 1, of: total),
                                    fraction: Double(index + 1) / Double(total)))
        }

        // No terminating frame — the device finalises once the last block acks.
        progress(UpdateProgress(phase: .done, fraction: 1))
    }
}
