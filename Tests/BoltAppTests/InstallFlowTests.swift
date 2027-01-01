import XCTest
import CryptoKit
import GodoxKit
@testable import BoltApp

final class InstallFlowTests: XCTestCase {
    private func file() throws -> FirmwareFile {
        guard let directory = ProcessInfo.processInfo.environment["BOLT_TRIAL_DIR"] else {
            throw XCTSkip("Provide the reviewed iT32 V1.18 file in BOLT_TRIAL_DIR")
        }
        return try FirmwareFile(contentsOf: URL(fileURLWithPath: directory).appendingPathComponent("iT32.bin"))
    }

    func testCancelPreservesFileAndRequiresNewApproval() throws {
        var flow = InstallFlow()
        try flow.prepare(file(), source: .godox, model: "iT32")
        let original = try XCTUnwrap(flow.review?.id)
        flow.cancel()
        XCTAssertNil(flow.approve(original))
        XCTAssertEqual(flow.selection?.firmware.version, "V1.18")
        flow.reopen()
        XCTAssertNil(flow.approve(original))
        let current = try XCTUnwrap(flow.review?.id)
        XCTAssertEqual(flow.approve(current)?.version, "V1.18")
        XCTAssertNil(flow.approve(current))
    }

    func testDisconnectClearsSelection() throws {
        var flow = InstallFlow()
        try flow.prepare(file(), source: .saved, model: "iT32")
        let original = try XCTUnwrap(flow.review?.id)
        flow.reset()
        flow.reopen()
        XCTAssertNil(flow.selection)
        XCTAssertNil(flow.approve(original))
    }

    func testRejectedReplacementCannotLeaveOldFileReady() throws {
        var flow = InstallFlow()
        try flow.prepare(file(), source: .godox, model: "iT32")
        let original = try XCTUnwrap(flow.review?.id)
        XCTAssertThrowsError(try flow.prepare(file(), source: .local, model: "iT32R"))
        XCTAssertNil(flow.selection)
        XCTAssertNil(flow.approve(original))
    }

    func testSonyArchiveAndWriteBoundary() throws {
        guard let url = ProcessInfo.processInfo.environment["BOLT_SONY_IMAGE"] else { throw XCTSkip("Supply an official iT30Pro S V1.07 file for this integration test.") }
        var bytes = try Data(contentsOf: URL(fileURLWithPath: url))
        let fw = try FirmwareFile(data: bytes)
        var flow = InstallFlow()
        try flow.prepare(fw, source: .saved, model: "iT30ProS")
        XCTAssertEqual(flow.review?.firmware.version, "V1.07")
        XCTAssertEqual(G3().plan(for: fw).count, 3 + 673 * 17)
        for model in ["iT30S", "V480S", "iT30ProC", "iT32", "iT30Pro"] {
            XCTAssertThrowsError(try fw.validateForWrite(to: model))
        }
        bytes[10] ^= 1
        let end = 672 * 1024
        bytes.replaceSubrange(end..<(end + 16), with: Data(Insecure.MD5.hash(data: bytes.prefix(end))))
        let changed = try FirmwareFile(data: bytes)
        XCTAssertEqual(changed.integrity, .verified)
        XCTAssertThrowsError(try changed.validateForWrite(to: "iT30ProS"))
    }
}
