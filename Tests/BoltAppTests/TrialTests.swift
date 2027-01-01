import XCTest
import GodoxKit
@testable import BoltApp

final class TrialTests: XCTestCase {
    func testTiers() {
        XCTAssertEqual(Support.tier("iT32"), .verified)
        XCTAssertEqual(Support.tier("iT30ProS"), .verified)
        XCTAssertEqual(Support.tier("V480"), .unsupported)
        XCTAssertEqual(Support.tier("iT30S"), .unsupported)
        XCTAssertEqual(Support.trials.count, 16)
        for model in Support.trials.keys {
            XCTAssertEqual(Support.tier(model), .experimental)
            XCTAssertTrue(G3().knownDevices.contains(model))
        }
    }

    func testGodoxFilesAndReporting() throws {
        guard let path = ProcessInfo.processInfo.environment["BOLT_TRIAL_DIR"] else {
            throw XCTSkip("Provide extracted Godox files as MODEL.bin")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        for model in Support.trials.keys {
            let url = URL(fileURLWithPath: path).appendingPathComponent(model + ".bin")
            let file = try FirmwareFile(contentsOf: url)
            XCTAssertThrowsError(try file.validateForWrite(to: model))
            XCTAssertThrowsError(try file.validateForWrite(to: model == "V480S" ? "V480N" : "V480S", allowExperimental: true))
            var bytes = try Data(contentsOf: url)
            bytes[0] ^= 1
            XCTAssertThrowsError(try FirmwareFile(data: bytes).validateForWrite(to: model, allowExperimental: true))
            var store = TrialReports(directory: dir)
            XCTAssertThrowsError(try store.begin(model: model, firmware: file, consent: false))
            try store.begin(model: model, firmware: file, consent: true)
            let id = try XCTUnwrap(store.pending?.id)
            store = TrialReports(directory: dir)
            XCTAssertThrowsError(try store.begin(model: model, firmware: file, consent: true))
            try store.select(false)
            store = TrialReports(directory: dir)
            XCTAssertEqual(store.pending?.outcome, "failure")
            XCTAssertThrowsError(try store.select(true))
            XCTAssertThrowsError(try store.clear(id: UUID()))
            try store.clear(id: id)
            XCTAssertNil(TrialReports(directory: dir).pending)
        }
    }
}
