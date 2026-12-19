import Foundation
import XCTest
@testable import CheryCore

final class VehicleAliasTests: XCTestCase {
    func testAliasesPersistPerVINAndCanBeClearedWithoutChangingCloudName() throws {
        let suite = "alias-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let aliases = VehicleAliases(defaults: defaults)
        aliases.set("  我的艾8  ", vin: "car-a")
        XCTAssertEqual(VehicleAliases(defaults: defaults).name(vin: "car-a", fallback: "原名称"), "我的艾8")
        XCTAssertEqual(aliases.name(vin: "car-b", fallback: "另一辆"), "另一辆")
        aliases.set(String(repeating: "车", count: 40), vin: "car-a")
        XCTAssertEqual(aliases.alias(vin: "car-a")?.count, 30)
        aliases.set(" \n ", vin: "car-a")
        XCTAssertEqual(aliases.name(vin: "car-a", fallback: "原名称"), "原名称")
    }
}
