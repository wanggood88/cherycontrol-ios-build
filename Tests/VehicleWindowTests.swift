import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class VehicleWindowTests: XCTestCase {
    func testFourPositionsAreMappedIndependently() {
        let snapshot = VehicleSnapshot(from: .object([
            "frontLeftWindowState": .string("open"), "frontRightWindowState": .string("closed"),
            "backLeftWindowState": .string("vent"), "backRightWindowState": .string("closed"),
            "windowStatus": .string("0")
        ]))
        XCTAssertEqual(snapshot.windowReadings.map(\.position.title), ["左前", "右前", "左后", "右后"])
        XCTAssertEqual(snapshot.windowReadings.map(\.state), [.open, .closed, .vent, .closed])
        XCTAssertEqual(snapshot.windowState, "部分开启")
    }
    func testMissingOrUnverifiedPerWindowValuesNeverBecomeAllClosedOrVent() {
        let snapshot = VehicleSnapshot(from: .object(["frontLeftWindowState": .number(255)]))
        XCTAssertEqual(snapshot.windowReadings.count, 4)
        XCTAssertEqual(snapshot.windowReadings[0].label, "未识别（255）")
        XCTAssertEqual(snapshot.windowReadings[1].label, "未上报")
        XCTAssertEqual(snapshot.windowState, "部分状态未知")
        let empty = VehicleSnapshot(from: .object([:]))
        XCTAssertTrue(empty.windowReadings.isEmpty)
        XCTAssertNil(empty.windowState)
    }
    func testLegacyAggregateRemainsSupportedAndFullyClosedRequiresAllFour() {
        XCTAssertEqual(VehicleSnapshot(from: .object(["windowStatus": .string("0")])).windowState, "已关闭")
        var fields = Dictionary(uniqueKeysWithValues: ["frontLeft", "frontRight", "backLeft", "backRight"].map { ($0 + "WindowState", JSON.string("closed")) })
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "已关闭")
        fields.removeValue(forKey: "backRightWindowState")
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "部分状态未知")
    }
    func testConfirmedNumericTelemetryDoesNotReuseControlEnums() {
        var fields = Dictionary(uniqueKeysWithValues: ["frontLeft", "frontRight", "backLeft", "backRight"].map { ($0 + "WindowState", JSON.number(2)) })
        let closed = VehicleSnapshot(from: .object(fields))
        XCTAssertEqual(closed.windowState, "已关闭")
        XCTAssertTrue(closed.windowReadings.allSatisfy { $0.state == .closed })
        fields["frontLeftWindowState"] = .string("1")
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "部分开启")
        for key in Array(fields.keys) { fields[key] = .number(1) }
        let notClosed = VehicleSnapshot(from: .object(fields))
        XCTAssertEqual(notClosed.windowState, "未关闭")
        XCTAssertTrue(notClosed.windowReadings.allSatisfy { $0.label == "未关闭" })
        XCTAssertNotEqual(notClosed.windowState, "通风中")
        fields["frontRightWindowState"] = .number(0)
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "部分开启")
        for key in Array(fields.keys) { fields[key] = .number(0) }
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "已关闭")
        fields["frontRightWindowState"] = .number(255)
        XCTAssertEqual(VehicleSnapshot(from: .object(fields)).windowState, "部分状态未知")
    }

    func testRecordedVentOpenCloseSequence() {
        for (value, summary, state) in [(1, "未关闭", VehicleWindowReading.State.notClosed), (3, "已打开", .open), (2, "已关闭", .closed)] {
            let fields = Dictionary(uniqueKeysWithValues: VehicleWindowReading.Position.allCases.map { ($0.rawValue + "WindowState", JSON.number(Double(value))) })
            let snapshot = VehicleSnapshot(from: .object(fields))
            XCTAssertEqual(snapshot.windowState, summary)
            XCTAssertTrue(snapshot.windowReadings.allSatisfy { $0.state == state })
            XCTAssertEqual(VehicleClosureStatus(snapshot: snapshot).hasUnclosed, value != 2)
        }
    }

}
