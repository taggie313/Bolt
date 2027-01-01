import XCTest
@testable import GodoxKit
@testable import BoltApp

final class BetaFourTests: XCTestCase {
    func testCompetingUpdaterCannotAcquireLease() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try withExtendedLifetime(UpdaterLease(directory: directory)) {
            XCTAssertThrowsError(try UpdaterLease(directory: directory)) { error in
                guard case HIDError.busy = error else { return XCTFail("Unexpected lease error") }
            }
        }
        XCTAssertNoThrow(try UpdaterLease(directory: directory))
    }

    func testInterruptedTransferSurvivesRestart() throws {
        var record = DeviceRecord(serialNumber: "A", deviceID: "iT32", firstSeen: Date(), lastSeen: Date(),
                                  lastFlashedVersion: "V1.16", confirmedVersion: "V1.16")
        record.beginTransfer()
        let saved = try JSONDecoder().decode(DeviceRecord.self, from: JSONEncoder().encode(record))
        XCTAssertNil(saved.knownVersion)
        XCTAssertEqual(saved.transferUnfinished, true)
        XCTAssertEqual(saved.lastFlashedVersion, "V1.16")
    }

    func testAnonymousUnitsHaveNoOfflineBaseline() throws {
        let record = DeviceRecord(serialNumber: "", deviceID: "iT32", firstSeen: Date(), lastSeen: Date(),
                                  confirmedVersion: "V1.16")
        let catalog = try Catalog.parse(Data(#"{"Firmwares":[{"device_id":"iT32","version":"V1.18"}]}"#.utf8))
        XCTAssertTrue(PreviousFlash.rows([record], catalog: catalog).isEmpty)
        XCTAssertTrue(Sweep.run(catalog: catalog, records: [record]).isEmpty)
    }
}
