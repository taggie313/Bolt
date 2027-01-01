import XCTest
import CryptoKit
@testable import GodoxKit

final class FrameTests: XCTestCase {

    /// The exact identify frame the stock updater puts on the wire, and the
    /// exact reply an iT32 sends back. Captured 2026-09-06. If a refactor ever
    /// changes a byte of this, the protocol has been broken.
    func testIdentifyFrameMatchesCapture() {
        let frame = Frame(command: .readDeviceID)
        var expected = [UInt8](repeating: 0, count: 64)
        expected[0] = 0xAA; expected[1] = 0x55; expected[2] = 0xA0
        expected[62] = 0x01; expected[63] = 0x9F      // checksum 0xAA + 0x55
        XCTAssertEqual(frame.bytes, expected)
    }

    func testCapturedReplyValidatesAndDecodes() {
        var reply = [UInt8](repeating: 0, count: 64)
        reply[0] = 0xAA; reply[1] = 0x55; reply[2] = 0xA1
        reply[3] = 0x69; reply[4] = 0x54; reply[5] = 0x33; reply[6] = 0x32   // "iT32"
        reply[62] = 0x02; reply[63] = 0xC2
        let frame = Frame(raw: reply)
        XCTAssertTrue(frame.isChecksumValid)
        XCTAssertEqual(frame.payloadString, "iT32")
        XCTAssertFalse(frame.isAcknowledgement, "0xA1 is the identify reply, not an ack")
    }

    /// timerEvent treats any valid non-0xA1 frame as an acknowledgement.
    func testAnyValidNonIdentityFrameIsAnAck() {
        for command: UInt8 in [0x00, 0x02, 0x08, 0x5A, 0xFF] {
            var bytes = [UInt8](repeating: 0, count: 64)
            bytes[0] = 0xAA; bytes[1] = 0x55; bytes[2] = command
            var frame = Frame(raw: bytes); frame.seal()
            XCTAssertTrue(frame.isAcknowledgement, "0x\(String(command, radix: 16)) should ack")
        }
    }

    func testChecksumRejectsCorruption() {
        var frame = Frame(command: .beginUpdate)
        XCTAssertTrue(frame.isChecksumValid)
        var bytes = frame.bytes
        bytes[10] ^= 0xFF
        frame = Frame(raw: bytes)
        XCTAssertFalse(frame.isChecksumValid)
    }

    /// Block 0 is all zeros under any byte order — the bug that hid here.
    func testBlockIndexIsBigEndian() {
        let g3 = G3()
        let block = [UInt8](repeating: 0, count: 1024)
        let first = g3.blockHeaderPayload(index: 0, block: block)
        XCTAssertEqual(Array(first.prefix(4)), [0, 0, 0, 0])

        let second = g3.blockHeaderPayload(index: 1, block: block)
        XCTAssertEqual(Array(second.prefix(4)), [0, 0, 0, 1],
                       "big-endian; little-endian would give 01 00 00 00")

        let far = g3.blockHeaderPayload(index: 0x0102_0304, block: block)
        XCTAssertEqual(Array(far.prefix(4)), [0x01, 0x02, 0x03, 0x04])
    }

    func testBlockChecksumIsPlainByteSum() {
        let block = [UInt8](repeating: 0xFF, count: 1024)          // 1024 * 255
        let payload = G3().blockHeaderPayload(index: 0, block: block)
        let sum = (UInt32(payload[4]) << 24) | (UInt32(payload[5]) << 16)
                | (UInt32(payload[6]) << 8) | UInt32(payload[7])
        XCTAssertEqual(sum, 1024 * 255)
    }
}

final class FirmwareVersionTests: XCTestCase {

    /// The case a string compare gets wrong, and Godox ships both.
    func testNumericOrderingNotLexical() {
        XCTAssertTrue(FirmwareVersion("V1.9") < FirmwareVersion("V1.17"))
        XCTAssertFalse(FirmwareVersion("V1.17") < FirmwareVersion("V1.9"))
    }

    func testEqualityAcrossFormatting() {
        XCTAssertEqual(FirmwareVersion("V1.17"), FirmwareVersion("1.17"))
        XCTAssertEqual(FirmwareVersion("V1.17"), FirmwareVersion("v1.17"))
    }

    func testMajorBeatsMinor() {
        XCTAssertTrue(FirmwareVersion("V1.99") < FirmwareVersion("V2.0"))
    }

    func testUnparsableIsFlaggedNotTreatedAsZero() {
        for bad in ["", "unknown", "V1..17", "V1.x"] {
            XCTAssertFalse(FirmwareVersion(bad).isParsable)
        }
        XCTAssertTrue(FirmwareVersion("V1.17").isParsable)
    }
}

final class FingerprintTests: XCTestCase {
    private func container(name: String, payload: [UInt8]) -> Data {
        var bytes = payload
        let nameBytes = Array(name.utf8)
        bytes += nameBytes
        bytes += [UInt8(nameBytes.count & 0xFF), UInt8((nameBytes.count >> 8) & 0xFF)]
        bytes += FirmwareFile.magic
        return Data(bytes)
    }

    /// Two versions must fingerprint distinctly, and a simulated flash dump must
    /// resolve to the right one at the right offset — the exact thing the SWD
    /// dump will feed in.
    func testIdentifiesVersionInSimulatedDump() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bolt-fp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = FirmwareArchive(directory: dir)

        let a = container(name: "iT32_V1.16_x.bin", payload: [UInt8](repeating: 0xA5, count: 4096))
        let b = container(name: "iT32_V1.17_x.bin", payload: [UInt8](repeating: 0x5A, count: 4096))
        try archive.store(a, as: FirmwareFile(data: a))
        try archive.store(b, as: FirmwareFile(data: b))

        XCTAssertNotEqual(
            FirmwareFingerprint.fingerprint(of: try FirmwareFile(data: a)),
            FirmwareFingerprint.fingerprint(of: try FirmwareFile(data: b)),
            "distinct versions must have distinct fingerprints")

        // Full-flash dump: 0xC000 bootloader region + V1.17 payload + 0xFF pad.
        let payloadB = [UInt8](try FirmwareFile(data: b).payload)
        var dump = [UInt8](repeating: 0xFF, count: 0xC000) + payloadB
        dump += [UInt8](repeating: 0xFF, count: 1024)
        let m = FirmwareFingerprint.identify(dump: Data(dump), archive: archive)
        XCTAssertEqual(m?.version, "V1.17")
        XCTAssertEqual(m?.appOffset, 0xC000)

        // A device with an unknown image must not false-match.
        let unknown = [UInt8](repeating: 0xFF, count: 0xC000) + [UInt8](repeating: 0x11, count: 4096)
        XCTAssertNil(FirmwareFingerprint.identify(dump: Data(unknown), archive: archive))
    }

    func testArchiveDedupesAndFiltersByDevice() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bolt-arch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = FirmwareArchive(directory: dir)
        let a = container(name: "iT32_V1.17_x.bin", payload: [UInt8](repeating: 0x5A, count: 32))
        try archive.store(a, as: FirmwareFile(data: a))
        try archive.store(a, as: FirmwareFile(data: a))          // same version again
        XCTAssertEqual(archive.entries().count, 1, "re-storing a version must dedupe")
        XCTAssertEqual(archive.versions(forDeviceID: "iT32").count, 1)
        XCTAssertEqual(archive.versions(forDeviceID: "V860IIIC").count, 0)
    }
}

final class FirmwareFileTests: XCTestCase {

    private func container(name: String, payload: [UInt8]) -> Data {
        var bytes = payload
        let nameBytes = Array(name.utf8)
        bytes += nameBytes
        bytes += [UInt8(nameBytes.count & 0xFF), UInt8((nameBytes.count >> 8) & 0xFF)]
        bytes += FirmwareFile.magic
        return Data(bytes)
    }

    func testParsesTrailer() throws {
        let fw = try FirmwareFile(data: container(name: "iT32_V1.17_神牛.bin",
                                                  payload: [UInt8](repeating: 0xAB, count: 2048)))
        XCTAssertEqual(fw.deviceID, "iT32")
        XCTAssertEqual(fw.version, "V1.17")
        XCTAssertEqual(fw.byteCount, 2048)
        XCTAssertEqual(fw.blockCount, 2)
    }

    func testBlockCountRoundsUp() throws {
        let fw = try FirmwareFile(data: container(name: "iT32_V1.0_x.bin",
                                                  payload: [UInt8](repeating: 0, count: 1025)))
        XCTAssertEqual(fw.blockCount, 2)
    }

    func testShortBlockIsPaddedWithFF() throws {
        let fw = try FirmwareFile(data: container(name: "iT32_V1.0_x.bin",
                                                  payload: [UInt8](repeating: 0x11, count: 10)))
        let block = fw.block(0)
        XCTAssertEqual(block.count, 1024)
        XCTAssertEqual(block[9], 0x11)
        XCTAssertEqual(block[10], 0xFF, "erased-flash padding")
    }

    /// Godox appends md5(image) to the image. It is a hash, not a signature —
    /// integrity only — but a corrupt download must still never be written.
    func testEmbeddedDigestVerifies() throws {
        var body = [UInt8](repeating: 0x5A, count: 2048)
        var payload = body
        payload += Array(Insecure.MD5.hash(data: Data(body)))
        let good = try FirmwareFile(data: container(name: "iT32_V1.0_x.bin", payload: payload))
        XCTAssertEqual(good.integrity, .verified)
        XCTAssertEqual(good.image.count, 2048)

        body[100] ^= 0xFF                       // one flipped bit
        var broken = body
        broken += Array(Insecure.MD5.hash(data: Data([UInt8](repeating: 0x5A, count: 2048))))
        let bad = try FirmwareFile(data: container(name: "iT32_V1.0_x.bin", payload: broken))
        guard case .mismatch = bad.integrity else {
            return XCTFail("a flipped byte must be caught, got \(bad.integrity)")
        }
    }

    /// Real name from the iT30Pro S image: two fields, no trailing Chinese
    /// field, so the version carries the ".bin" extension — and the device
    /// field concatenates three models with no separator.
    func testParsesTwoFieldNameFromRealFirmware() throws {
        let fw = try FirmwareFile(data: container(name: "iT30ProSiT30SV480S_V1.07.bin",
                                                  payload: [UInt8](repeating: 0, count: 64)))
        XCTAssertEqual(fw.version, "V1.07", "the .bin extension must not leak into the version")
        XCTAssertTrue(fw.matches(deviceID: "iT30ProS"))
        XCTAssertTrue(fw.matches(deviceID: "iT30S"))
        XCTAssertTrue(fw.matches(deviceID: "V480S"))
        XCTAssertFalse(fw.matches(deviceID: "iT32"))
    }

    func testRejectsFileWithoutMagic() {
        let junk = Data([UInt8](repeating: 0x42, count: 512))
        XCTAssertThrowsError(try FirmwareFile(data: junk))
    }

    func testArchiveRequiresOneImageAndUsesFixedPaths() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let data = container(name: "iT32_V1.17.bin", payload: [1, 2, 3])
        let zip = dir.appendingPathComponent("test.zip")
        func add(_ filename: String) throws {
            try data.write(to: dir.appendingPathComponent(filename))
            let task = Process()
            task.currentDirectoryURL = dir
            task.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            task.arguments = ["-q", zip.path, filename]
            try task.run()
            task.waitUntilExit()
            XCTAssertEqual(task.terminationStatus, 0)
        }
        try add("notes.pdf")
        XCTAssertThrowsError(try FirmwareDownloader.unpack(zip))
        try add("first.BIN")
        let (fw, bin, pdf) = try FirmwareDownloader.unpack(zip)
        defer { try? FileManager.default.removeItem(at: bin.deletingLastPathComponent()) }
        XCTAssertEqual(fw.version, "V1.17")
        XCTAssertEqual(bin.lastPathComponent, "firmware.bin")
        XCTAssertEqual(try Data(contentsOf: bin), data)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(pdf)), data)
        try add("second.bin")
        XCTAssertThrowsError(try FirmwareDownloader.unpack(zip))
    }

    func testWriteEligibility() throws {
        var bytes = [UInt8](repeating: 0, count: 900 * 1024)
        bytes += Insecure.MD5.hash(data: Data(bytes))
        func check(_ name: String, model: String = "iT32") throws {
            try FirmwareFile(data: container(name: name, payload: bytes)).validateForWrite(to: model)
        }
        XCTAssertThrowsError(try check("iT32_V1.17_神牛.bin"))
        XCTAssertThrowsError(try check("iT32_V1.017.bin"))
        if let image = ProcessInfo.processInfo.environment["BOLT_IT32_IMAGE"] {
            try FirmwareFile(contentsOf: URL(fileURLWithPath: image)).validateForWrite(to: "iT32")
        }
        for version in ["V1.16", "V1.18", "V1.19"] {
            XCTAssertThrowsError(try check("iT32_\(version).bin"))
        }
        XCTAssertFalse(Support.eligible("iT32", version: "V1.19"))
        if let path = ProcessInfo.processInfo.environment["BOLT_IT32_IMAGE"] {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            for version in Support.it32Images.keys {
                let url = dir.appendingPathComponent("iT32_\(version).bin")
                if FileManager.default.fileExists(atPath: url.path) {
                    try FirmwareFile(contentsOf: url).validateForWrite(to: "iT32")
                }
            }
        }
        for name in ["iT32R_V1.18.bin", "iT32_Unknown_Model_V1.18.bin",
                     "iT32_V1.18_special.bin", "iT32_V1.18.bin\n", "iT32_Vx.bin"] {
            XCTAssertThrowsError(try check(name))
        }
        XCTAssertThrowsError(try check("iT32_V1.18.bin", model: "iT32R"))
        XCTAssertThrowsError(try check("V480S_V1.18.bin", model: "V480S"))
        bytes[0] ^= 1
        XCTAssertThrowsError(try check("iT32_V1.18.bin"))
        bytes = [UInt8](repeating: 0, count: 1024)
        bytes += Insecure.MD5.hash(data: Data(bytes))
        XCTAssertThrowsError(try check("iT32_V1.18.bin"))
    }

    func testDeviceMatchingRequiresWholeIdentifier() throws {
        let fw = try FirmwareFile(data: container(name: "AD200Pro_V2.3_x.bin",
                                                  payload: [UInt8](repeating: 0, count: 16)))
        XCTAssertTrue(fw.matches(deviceID: "AD200Pro"))
        XCTAssertFalse(fw.matches(deviceID: "AD200"))
        XCTAssertFalse(fw.matches(deviceID: "AD200ProII"))
        XCTAssertFalse(fw.matches(deviceID: ""))
    }
}
