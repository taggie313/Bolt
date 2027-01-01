import AppKit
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

extension BetaFourTests {
    func testUnknownAndDowngradeRequireExplicitConsent() {
        for current in [nil, FirmwareVersion(""), FirmwareVersion("V1.18")] {
            let risk = VersionRisk(current: current, target: "V1.17")
            XCTAssertFalse(risk.permits(acknowledged: false))
            XCTAssertTrue(risk.permits(acknowledged: true))
        }
        XCTAssertTrue(VersionRisk(current: FirmwareVersion("V1.16"), target: "V1.17").permits(acknowledged: false))
    }

    @MainActor func testTransferGuardWithoutMainWindow() async {
        let app = NSApplication.shared
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let protection = TransferWindowGuard()
        let delegate = TerminationGuard()
        delegate.protection = protection
        XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateNow)
        for _ in 0..<2 {
            protection.setActive(true)
            protection.attach(window)
            XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateCancel)
            XCTAssertFalse(window.styleMask.contains(.closable))
            protection.setActive(false)
            XCTAssertTrue(window.styleMask.contains(.closable))
            XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateNow)
        }
        window.close()
    }
}

extension BetaFourTests {
    func testDelayedReportIsScopedToOneTransferAndDoesNotRevealSerial() throws {
        let id = UUID()
        var record = DeviceRecord(serialNumber: "DEMO", deviceID: "V480O", firstSeen: Date(), lastSeen: Date(),
                                  lastFlashedVersion: "V1.03", reportID: id)
        let report = TrialReport(id: id, model: record.deviceID, version: "V1.03", localDeviceID: record.id)
        XCTAssertEqual(report.localSerial, "DEMO")
        XCTAssertFalse(String(decoding: try report.payload, as: UTF8.self).contains("DEMO"))
        XCTAssertTrue(record.acceptsReport(id))
        XCTAssertFalse(record.acceptsReport(UUID()))
        record.confirmedVersion = "V1.02"
        XCTAssertFalse(record.acceptsReport(id))
        record.beginTransfer()
        XCTAssertNil(record.reportID)
        XCTAssertFalse(record.acceptsReport(id))
    }
}
