import CheryVehicleSDK
import XCTest
@testable import CheryCore

final class ProtocolTests: XCTestCase {
    func testVehicleParsingAndPlatformCheck() throws {
        XCTAssertThrowsError(try Vehicle(.object(["vin": .string("bad")])))
        XCTAssertThrowsError(try Vehicle(.object(["vin": .string("LVTDEMO1234567890")])))

        let nonNTSP = try Vehicle(.object([
            "vin": .string("LVTDEMA1234567890"),
            "carName": .string("瑞虎"),
            "platform": .number(1)
        ]))
        XCTAssertFalse(nonNTSP.isNTSP)
        XCTAssertTrue(nonNTSP.isDTSP)
        XCTAssertTrue(nonNTSP.supportsRemoteControl)
        XCTAssertEqual(nonNTSP.platformLabel, "DTSP 云端")
        XCTAssertEqual(nonNTSP.name, "瑞虎")

        let ntsp = try Vehicle(.object([
            "vin": .string("LVTDEMA1234567890"),
            "vehicleName": .string("瑞虎 8 PRO"),
            "platform": .number(0)
        ]))
        XCTAssertTrue(ntsp.isNTSP)
        XCTAssertEqual(ntsp.shortVIN, "7890")
    }

    func testPlatformValuesDoNotMislabelUnknownAsNonNTSP() throws {
        for value in [JSON.number(0), .string("0")] {
            let car = try Vehicle(.object(["vin": .string("LVTDEMA1234567890"), "platform": value]))
            XCTAssertTrue(car.isNTSP)
        }
        let unknown = try Vehicle(.object(["vin": .string("LVTDEMA1234567890")]))
        XCTAssertFalse(unknown.isNTSP)
        XCTAssertEqual(unknown.platformLabel, "平台未知")
        let unsupported = try Vehicle(vin: "LVTDEMA1234567890", name: "测试", platform: "1")
        XCTAssertFalse(unsupported.isNTSP)
        XCTAssertEqual(unsupported.platformDiagnostic, "platform：1")
    }

    func testVehicleSnapshotParsing() {
        let json = JSON.object([
            "doorLock": .string("0"),
            "engineState": .string("1"),
            "oilSurplus": .number(76),
            "mileageSurplus": .number(528),
            "odometer": .number(12860),
            "time": .string("20:14")
        ])
        let snapshot = VehicleSnapshot(from: json)
        XCTAssertEqual(snapshot.isLocked, true)
        XCTAssertEqual(snapshot.isEngineRunning, true)
        XCTAssertEqual(snapshot.fuelPercent, "76")
        XCTAssertEqual(snapshot.rangeKm, "528")
        XCTAssertEqual(snapshot.odometerKm, "12860")
        XCTAssertEqual(snapshot.updatedAt, "20:14")
    }

    func testCommandFailureShowsServerExplanationAndLiteralUnknownCodes() {
        let failed = CommandResult("failed", "1", reasons: [.object(["code": .string("11")])], message: "车门未上锁，无法远控")
        XCTAssertEqual(CommandFailureDescription.message(for: failed), "车门未上锁，无法远控（原因码：11）")
        let unknown = CommandResult("failed", "1", reasons: [.object(["code": .string("53")]), .object(["code": .string("68")])])
        XCTAssertEqual(CommandFailureDescription.message(for: unknown), "车辆执行失败，请核实车辆状态（原因码：53、68）")
    }

    func testRiskClassificationForActions() {
        XCTAssertFalse(VehicleAction.lock.isHighRisk)
        XCTAssertFalse(VehicleAction.findCar.isHighRisk)
        XCTAssertFalse(VehicleAction.windowClose.isHighRisk)
        XCTAssertTrue(VehicleAction.unlock.isHighRisk)
        XCTAssertTrue(VehicleAction.engineStart.isHighRisk)
        XCTAssertTrue(VehicleAction.tailgateOpen.isHighRisk)
    }
}
