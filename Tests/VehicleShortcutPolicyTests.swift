import XCTest
@testable import CheryCore

final class VehicleShortcutPolicyTests: XCTestCase {
    func testExplicitVINCannotFallBackToFirstVehicleOrAnotherAccount() throws {
        let first = try Vehicle(vin: "LVTDEMA1234567890", name: "第一辆", platform: "0")
        let second = try Vehicle(vin: "LVTDEMA1234567891", name: "第二辆", platform: "1")
        XCTAssertEqual(try VehicleShortcutPolicy.vehicle(id: second.vin, from: [first, second]), second)
        XCTAssertThrowsError(try VehicleShortcutPolicy.vehicle(id: "", from: [first, second]))
        XCTAssertThrowsError(try VehicleShortcutPolicy.vehicle(id: second.vin, from: [first]))
        let unsupported = try Vehicle(vin: "LVTDEMA1234567892", name: "未支持", platform: "3")
        XCTAssertThrowsError(try VehicleShortcutPolicy.vehicle(id: unsupported.vin, from: [unsupported]))
    }
    func testShortcutClimateParametersAreValidated() throws {
        XCTAssertNoThrow(try VehicleShortcutPolicy.validate(temperature: 16, minutes: 5))
        XCTAssertNoThrow(try VehicleShortcutPolicy.validate(temperature: 30, minutes: 30))
        XCTAssertThrowsError(try VehicleShortcutPolicy.validate(temperature: 31, minutes: 10))
        XCTAssertThrowsError(try VehicleShortcutPolicy.validate(temperature: 24, minutes: 0))
    }
    func testUnknownSnapshotIsNeverReportedAsLockedOrCurrent() throws {
        let car = try Vehicle(vin: "LVTDEMA1234567890", name: "测试", platform: "0")
        let summary = VehicleShortcutPolicy.summary(.empty, car: car)
        XCTAssertTrue(summary.contains("锁车状态未知"))
        XCTAssertFalse(summary.contains("已锁车"))
        XCTAssertTrue(summary.contains("云端上报时间"))
        XCTAssertFalse(summary.contains(car.vin))
        XCTAssertTrue(summary.contains("7890"))
    }
}
