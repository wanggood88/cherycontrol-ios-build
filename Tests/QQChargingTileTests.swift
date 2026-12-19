import Foundation
import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class QQChargingTileTests: XCTestCase {
    func testQQChargingPagePersistsLayoutAndRejectsCommandParameters() throws {
        let car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "QQ3", platform: "qq")
        let suite = "qq-charging-tile-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ControlAreaStore(defaults: defaults)
        let tile = ConfiguredControl(title: "我的预约", action: ConfiguredControl.qqChargingPageAction, customSize: .init(width: 6, height: 4))
        try store.save([tile], for: car)
        let restored = try XCTUnwrap(store.load(for: car).first)
        XCTAssertEqual(restored, tile)
        XCTAssertTrue(restored.opensQQChargeSchedule)
        XCTAssertNil(restored.basicAction)
        XCTAssertEqual(ControlCategory.category(for: restored.action), .plans)
        var malformed = tile
        malformed.parameters = ["enabled": .bool(true)]
        XCTAssertThrowsError(try ControlLibrary.validate(malformed, vehicle: car))
        let other = try Vehicle(vin: car.vin, name: "奇瑞", platform: "0")
        XCTAssertFalse(ControlLibrary.allows(tile.action, vehicle: other))
    }
}
