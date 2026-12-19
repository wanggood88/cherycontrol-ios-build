import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class PureElectricVehicleTests: XCTestCase {
    func vehicle(_ power: String) throws -> Vehicle {
        try Vehicle(.object(["vin": .string("LAAAAAAAAAAAAAAAA"), "platform": .number(0), "powerType": .string(power), "vehicleName": .string("合成车型")]))
    }
    func testPureEVSampleFieldsAndSummary() throws {
        let car = try vehicle("1")
        XCTAssertTrue(car.isPureElectric)
        let raw: JSON = .object(["electricitySurplus": .string("39"), "pureElectricRange": .string("201"), "electricitymileageCltc": .string("258"), "electricitymileageWltc": .string("215"), "oilSurplus": .string("65535"), "mileageSurplus": .string("0"), "odometer": .string("2105"), "engineState": .string("0")])
        let state = VehicleSnapshot(from: raw)
        XCTAssertEqual(state.batteryPercent, "39")
        XCTAssertEqual(state.electricRangeKm, "201")
        XCTAssertEqual(state.electricRangeCltcKm, "258")
        XCTAssertEqual(state.electricRangeWltcKm, "215")
        XCTAssertEqual(state.fuelPercent, "—")
        XCTAssertEqual(state.odometerKm, "2105")
        let summary = VehicleShortcutPolicy.summary(state, car: car)
        XCTAssertTrue(summary.contains("纯电续航 201"))
        XCTAssertFalse(summary.contains("油量"))
        XCTAssertFalse(summary.contains("发动机"))
    }
    func testRangePrioritySentinelsAndValidZeroOr255() {
        let fallback: JSON = .object(["electricitymileage": .number(65535), "pureElectricRange": .number(201)])
        XCTAssertEqual(fallback.energy.electricRange, 201)
        XCTAssertEqual(JSON.object(["electricitymileage": .number(0), "pureElectricRange": .number(201)]).energy.electricRange, 0)
        XCTAssertEqual(JSON.object(["electricitymileage": .number(255)]).energy.electricRange, 255)
        XCTAssertNil(JSON.object(["pureElectricRange": .number(4294967295)]).energy.electricRange)
        XCTAssertNil(JSON.object(["electricitySurplus": .number(65535)]).energy.batteryPercent)
    }
    func testFuelAndHybridMappingsRemainSeparateAndEngineIsNotOfferedForEV() throws {
        for code in ["2", "3", "99"] { XCTAssertFalse(try vehicle(code).isPureElectric) }
        let ev = try vehicle("1")
        XCTAssertFalse(ControlLibrary.allows("basic:engineStart", vehicle: ev))
        XCTAssertFalse(ControlLibrary.allows("basic:engineStop", vehicle: ev))
        XCTAssertFalse(ControlLibrary.allows("engine", vehicle: ev))
        XCTAssertFalse(ControlLibrary.definitions(for: ev).contains { $0.0 == "engine" })
        XCTAssertTrue(ControlLibrary.allows("basic:airOn", vehicle: ev))
        XCTAssertTrue(ControlLibrary.allows("engine", vehicle: try vehicle("3")))
        let fuel = VehicleSnapshot(from: .object(["oilSurplus": .number(76), "mileageSurplus": .number(528)]))
        XCTAssertEqual(fuel.fuelPercent, "76"); XCTAssertEqual(fuel.rangeKm, "528")
    }
}
