import XCTest
@testable import GodoxKit
@testable import BoltApp

final class FlashHistoryTests: XCTestCase {
    private func record(_ model: String, _ serial: String, _ version: String?) -> DeviceRecord {
        DeviceRecord(serialNumber: serial, deviceID: model, firstSeen: Date(), lastSeen: Date(),
                     lastFlashedVersion: version, lastFlashedAt: nil, confirmedVersion: version)
    }

    func testComparisonUsesEachUnitsOwnHistory() throws {
        let catalog = try Catalog.parse(Data(#"{"Firmwares":[{"device_id":"iT32","version":"V1.18"}]}"#.utf8))
        let rows = PreviousFlash.rows([
            record("iT32", "A", "V1.18"), record("iT32", "B", "V1.9"),
            record("iT32", "C", nil), record("iT32R", "A", "V1.00")
        ], catalog: catalog)
        XCTAssertEqual(rows.first?.id, "iT32#B")
        let states = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.result?.status) })
        XCTAssertEqual(states["iT32#B"] ?? nil, .updateAvailable)
        XCTAssertEqual(states["iT32#A"] ?? nil, .upToDate)
        XCTAssertEqual(states["iT32#C"] ?? nil, .unknownBaseline)
        XCTAssertEqual(states["iT32R#A"] ?? nil, .notInCatalog)
    }

    func testMissingCatalogKeepsHistoryWithoutClaimingCurrency() {
        let rows = PreviousFlash.rows([record("iT32", "A", "V1.17")], catalog: nil)
        XCTAssertEqual(rows.first?.record.lastFlashedVersion, "V1.17")
        XCTAssertNil(rows.first?.result)
        XCTAssertTrue(PreviousFlash.rows([], catalog: nil).isEmpty)
    }
}
