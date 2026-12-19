import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class ControlAppearanceTests: XCTestCase {
    func testPreferencesRoundTripAndInvalidDataDefaults() throws {
        var appearance = ControlAreaAppearance()
        appearance.spacing = 8; appearance.cornerRadius = 0; appearance.showHints = false; appearance.centered = true
        XCTAssertEqual(ControlAreaAppearance.decode(try JSONEncoder().encode(appearance)), appearance)
        XCTAssertEqual(ControlAreaAppearance.decode(Data("bad".utf8)), ControlAreaAppearance())
    }
    func testAppearanceLimitsKeepMinimumTouchHeight() {
        var appearance = ControlAreaAppearance()
        appearance.rowHeight = -1; appearance.spacing = -1; appearance.fontSize = 300; appearance.padding = -1; appearance.cornerRadius = .infinity
        let safe = appearance.clamped
        XCTAssertGreaterThanOrEqual(safe.rowHeight * 2 + safe.spacing, 44)
        XCTAssertEqual(safe.fontSize, 24); XCTAssertEqual(safe.padding, 4)
        XCTAssertTrue(safe.cornerRadius.isFinite)
    }
    func testCategorizationCoversAllCatalogActionsAndMatchesImportantFamilies() {
        for action in ControlCatalog.definitions.keys { XCTAssertTrue(ControlCategory.allCases.contains(ControlCategory.category(for: action))) }
        XCTAssertEqual(ControlCategory.category(for: "seat"), .comfort)
        XCTAssertEqual(ControlCategory.category(for: "charge_appoint_control"), .plans)
        XCTAssertEqual(ControlCategory.category(for: "charging_gun_control"), .energy)
        XCTAssertEqual(ControlCategory.category(for: "ota_upgrade_plan"), .plans)
        XCTAssertEqual(ControlCategory.category(for: "basic:engineStart"), .energy)
        XCTAssertEqual(ControlCategory.category(for: "zhiyun:trunkUnlock"), .body)
    }
}
