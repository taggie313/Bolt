import XCTest
import GodoxKit
@testable import BoltApp

final class UpdateGuideTests: XCTestCase {
    func testAllSupportedModelsHaveGuides() {
        for model in Array(Support.trials.keys) + ["iT32", "iT30ProS"] {
            let family = FlashFamily(model: model)
            XCTAssertNotNil(family, model)
            XCTAssertEqual(family?.steps.first?.control, .power)
            XCTAssertEqual(family?.rawValue.replacingOccurrences(of: " ", with: ""),
                           model.hasPrefix("iT32") ? model : String(model.dropLast()))
        }
        for model in ["", "iT32X", "iT30Pro", "V480L", "V1S"] {
            XCTAssertNil(FlashFamily(model: model))
        }
    }

    func testSavedGuideChecksExactMount() throws {
        let saved = try XCTUnwrap(GuideSelection(savedModel: "iT30ProS"))
        XCTAssertTrue(saved.matches("iT30ProS"))
        XCTAssertFalse(saved.matches("iT30ProC"))
        XCTAssertTrue(GuideSelection(family: .pro).matches("iT30ProC"))
        XCTAssertFalse(GuideSelection(family: .it32).matches("iT32R"))
    }

    func testConnectionSequenceByFamily() {
        for family in [FlashFamily.it32, .pro] {
            XCTAssertEqual(family.steps.map(\.control), [.power, .menu, .port, .upgrade])
        }
        XCTAssertEqual(FlashFamily.it32r.steps.map(\.control), [.power, .menu, .powerOff, .setAndPort])
        XCTAssertEqual(FlashFamily.mid.steps.map(\.control), [.power, .swipe, .powerOff, .port])
        XCTAssertEqual(FlashFamily.v480.steps.map(\.control), [.power, .swipe, .port, .checkUSB])
    }
}
