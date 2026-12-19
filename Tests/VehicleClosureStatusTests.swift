import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class VehicleClosureStatusTests: XCTestCase {
    private func closedFields() -> [String: JSON] {
        var result: [String: JSON] = ["doorLock": .string("0"), "trunkDoor": .string("0")]
        for position in ["frontLeft", "frontRight", "backLeft", "backRight"] {
            result[position + "WindowState"] = .string("2")
            result[position + "Door"] = .string("0")
        }
        return result
    }
    private func status(_ fields: [String: JSON]) -> VehicleClosureStatus { .init(snapshot: VehicleSnapshot(from: .object(fields))) }
    func testLockDoesNotSuppressOpenWindowOrTrunkWarning() {
        var fields = closedFields()
        XCTAssertEqual(status(fields).title, "门窗已关")
        fields["frontLeftWindowState"] = .string("1")
        XCTAssertEqual(status(fields).title, "车窗未关")
        XCTAssertTrue(status(fields).hasUnclosed)
        XCTAssertTrue(VehicleSnapshot(from: .object(fields)).isLocked == true)
        fields["trunkDoor"] = .string("1")
        XCTAssertEqual(status(fields).title, "门窗未关")
        fields["frontLeftWindowState"] = .string("2")
        XCTAssertEqual(status(fields).title, "尾箱未关")
    }
    func testUnavailableTailgateDoesNotClaimAllClosedOrDecodeOperatingCommands() {
        var fields = closedFields()
        fields.removeValue(forKey: "trunkDoor")
        fields["liftgateState"] = .string("0xFF")
        fields["liftgateOperateState"] = .string("2")
        fields["trunkLock"] = .string("0")
        XCTAssertEqual(status(fields).title, "尾箱状态待确认")
        XCTAssertTrue(status(fields).hasUnknown)
        XCTAssertFalse(status(fields).hasUnclosed)
        fields["frontRightWindowState"] = .string("1")
        XCTAssertEqual(status(fields).title, "车窗未关")
        XCTAssertTrue(status(fields).hasUnknown)
    }
    func testMissingDoorAndConflictingTrunkSignalsStayUnknown() {
        var fields = closedFields()
        fields.removeValue(forKey: "backLeftDoor")
        XCTAssertTrue(status(fields).hasUnknown)
        fields = closedFields()
        fields["liftgateState"] = .string("open")
        XCTAssertEqual(status(fields).readings.first { $0.kind == .trunk }?.state, .unknown)
        fields["trunkDoor"] = .string("open")
        XCTAssertEqual(status(fields).title, "尾箱未关")
    }
    func testZhiyunConfirmedClosedEnumsPreserveClosedState() {
        let snapshot = VehicleSnapshot(zhiyun: .object(closedFields()))
        let state = VehicleClosureStatus(snapshot: snapshot)
        XCTAssertFalse(state.hasUnknown)
        XCTAssertFalse(state.hasUnclosed)
        XCTAssertEqual(VehicleClosureStatus(snapshot: .empty).title, "门窗状态待确认")
    }
    func testAggregateWindowFallbackKeepsOpenWarning() {
        var fields = closedFields()
        for position in ["frontLeft", "frontRight", "backLeft", "backRight"] { fields.removeValue(forKey: position + "WindowState") }
        fields["windowStatus"] = .string("2")
        XCTAssertEqual(status(fields).title, "车窗未关")
        XCTAssertFalse(status(fields).hasUnknown)
    }
}
