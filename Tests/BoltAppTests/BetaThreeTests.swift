import XCTest
@testable import GodoxKit
@testable import BoltApp

final class BetaThreeTests: XCTestCase {
    func testLegacyTransfersAreNotConfirmations() throws {
        let json = #"{"deviceID":"iT32","serialNumber":"1","firstSeen":0,"lastSeen":1,"lastFlashedVersion":"V1.17"}"#
        var record = try JSONDecoder().decode(DeviceRecord.self, from: Data(json.utf8))
        XCTAssertNil(record.knownVersion)
        record.confirmedVersion = "V1.12"
        let saved = try JSONDecoder().decode(DeviceRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(saved.knownVersion, FirmwareVersion("V1.12"))
        XCTAssertEqual(saved.lastFlashedVersion, "V1.17")
    }

    func testManualVersions() {
        XCTAssertEqual(DeviceRecord.normalize(" v1.07 "), "V1.07")
        XCTAssertEqual(DeviceRecord.normalize("1.17"), "V1.17")
        for input in ["", "V", "1.", "1.2beta", "V1..2", "-1.2", "1", "vv1.0"] {
            XCTAssertNil(DeviceRecord.normalize(input))
        }
    }

    func testChangesBoundedByTargetAndDeduplicated() {
        let rows = ["V1.11", "V1.9", "V1.10", "V1.09", "V1.12"].map {
            ChangeRow(version: FirmwareVersion($0), notes: "notes")
        }
        let latest = ChangeRow(version: FirmwareVersion("V1.13"), notes: "latest")
        XCTAssertEqual(ChangeRow.rows(rows, latest: latest, since: FirmwareVersion("V1.9"),
                                      through: FirmwareVersion("V1.11")).map(\.id), ["V1.11", "V1.10"])
        XCTAssertEqual(ChangeRow.rows(rows, latest: latest, since: nil, through: nil).count, 5)
    }

    func testArchiveSeparatesRelatedModels() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = FirmwareArchive(directory: dir)
        try archive.storePDF(Data(), forDeviceID: "iT32R", version: "V1.20")
        XCTAssertNil(archive.changelogPDF(forDeviceID: "iT32"))
        try archive.storePDF(Data(), forDeviceID: "iT30ProSiT30SV480S", version: "V1.07")
        XCTAssertNotNil(archive.changelogPDF(forDeviceID: "iT30ProS"))
        XCTAssertNil(archive.changelogPDF(forDeviceID: "V480S"))
    }

    func testEligibility() {
        XCTAssertFalse(Support.eligible("V480S", version: "V1.07"))
        XCTAssertFalse(Support.eligible("iT30ProS", version: "V1.08"))
        XCTAssertFalse(Support.eligible("iT30S", version: "V1.07"))
        XCTAssertTrue(Support.eligible("V480S", version: "V1.03"))
        XCTAssertTrue(Support.eligible("iT32", version: "V1.18"))
    }

    func testOnlyPublicReportFieldsLeaveMac() throws {
        let report = TrialReport(id: UUID(), model: "V480S", version: "V1.03", outcome: "failure",
                                 reason: .restart, localDeviceID: "V480S#private")
        let body = try JSONDecoder().decode([String: String].self, from: report.payload)
        XCTAssertEqual(body, ["id": report.id.uuidString, "model": "V480S", "version": "V1.03",
                              "outcome": "failure", "reason": "restart"])
    }

    func testPendingReportsAcrossUpgradeAndRetry() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("pending-trial.json")
        let legacy = ["model": "V480S", "version": "V1.03", "id": UUID().uuidString, "outcome": "failure"]
        try JSONEncoder().encode(legacy).write(to: file)
        var reports = TrialReports(directory: directory)
        try reports.select(false, reason: .other)
        let payload = try XCTUnwrap(reports.pending).payload
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: payload), legacy)

        let current = TrialReport(id: UUID(), model: "V480S", version: "V1.03", localDeviceID: "V480S#private")
        try JSONEncoder().encode(current).write(to: file)
        reports = TrialReports(directory: directory)
        try reports.select(false, reason: .interrupted)
        reports = TrialReports(directory: directory)
        try reports.select(false, reason: .other)
        XCTAssertEqual(reports.pending?.reason, .interrupted)
    }
}
