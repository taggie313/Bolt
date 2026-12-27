import XCTest
@testable import GodoxKit

/// Parser tests use synthetic text shaped like the real PDF extraction —
/// including the two cases that actually broke on the iT32 document: a date on
/// its own line after a mid-table "Note:" sub-line, and a trailing manual
/// footer that must not leak into the last version.
final class ChangelogTests: XCTestCase {

    // Mirrors what PDFKit produced for the iT32 V1.17 instructions.
    private let sample = """
     Version         What's New                                                       Date
     V1.14           New function: long-press to power off.                  25/12/04
     V1.15           Issue: X5O defaults to High-Speed Sync
                     and cannot be turned off.
                     Note:To enable HSS, connect to iT32 first.
     26/01/09
     V1.16           Compatible with X5L and X5Cm triggers.                  26/02/10
     V1.17           Fixed misfiring with Nikon Z8 and Z9.                    26/4/10
    Note: For more details, download the newest instruction manual:
    www.godox.com.
    """

    func testAllVersionsAndDatesParsed() {
        let e = Changelog.select(Changelog.parse(sample), language: .english)
        XCTAssertEqual(e.map(\.versionRaw), ["V1.17", "V1.16", "V1.15", "V1.14"])
        XCTAssertEqual(e.first { $0.versionRaw == "V1.14" }?.date, "25/12/04")
        XCTAssertEqual(e.first { $0.versionRaw == "V1.16" }?.date, "26/02/10")
    }

    /// The regression: a "Note:" line must not truncate the entry before its
    /// date, which sits on its own line further down.
    func testDateOnOwnLineAfterNoteIsCaptured() {
        let v15 = Changelog.parse(sample).first { $0.versionRaw == "V1.15" }
        XCTAssertEqual(v15?.date, "26/01/09")
        XCTAssertTrue(v15?.notes.contains("Note:To enable") ?? false,
                      "mid-table Note: text belongs to the entry")
    }

    /// The trailing manual footer must not become part of V1.17.
    func testFooterDoesNotLeakIntoLastVersion() {
        let v17 = Changelog.parse(sample).first { $0.versionRaw == "V1.17" }
        XCTAssertNotNil(v17)
        XCTAssertFalse(v17?.notes.contains("instruction manual") ?? true)
        XCTAssertFalse(v17?.notes.contains("godox.com") ?? true)
        XCTAssertEqual(v17?.notes, "Fixed misfiring with Nikon Z8 and Z9.")
    }

    func testLanguageDetectionAndSelection() {
        let mixed = """
         V1.02           修复了一个问题。                                          25/03/01
         V1.02           Fixed a problem.                                         25/03/01
        """
        let all = Changelog.parse(mixed)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(Changelog.select(all, language: .english).first?.notes, "Fixed a problem.")
        XCTAssertEqual(Changelog.select(all, language: .chinese).first?.language, .chinese)
    }

    func testSinceFilterIsNumeric() {
        let e = Changelog.select(Changelog.parse(sample), language: .english)
            .filter { $0.version > FirmwareVersion("V1.15") }
        XCTAssertEqual(e.map(\.versionRaw), ["V1.17", "V1.16"])
    }
}
