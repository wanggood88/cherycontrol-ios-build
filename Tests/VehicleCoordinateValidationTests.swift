import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class VehicleCoordinateValidationTests: XCTestCase {
    func testNumericAliasesAndRanges() throws {
        let valid = try VehicleCoordinate(json: .object(["lat": .string(" 31.2 "), "lon": .number(121.5)]))
        XCTAssertEqual(valid.latitude, 31.2)
        XCTAssertNoThrow(try VehicleCoordinate(json: .object(["latitude": .number(0), "longitude": .number(121)])))
        for point: JSON in [
            .object(["lat": .number(0), "lon": .number(0)]),
            .object(["lat": .number(91), "lon": .number(121)]),
            .object(["lat": .number(31), "lon": .number(181)]),
            .object(["lat": .string("NaN"), "lon": .number(121)]),
            .object(["lat": .string("[REDACTED]"), "lon": .number(121)]),
            .object(["lat": .number(31)]),
            .object(["latitude": .number(31), "lat": .number(32), "lon": .number(121)])
        ] { XCTAssertThrowsError(try VehicleCoordinate(json: point)) }
    }
    func testNestedCoordinatesValidateVehicleIdentity() throws {
        let vin = "LAAAAAAAAAAAAAAAA"
        let point: JSON = .object(["lat": .number(31), "lon": .number(121)])
        XCTAssertNoThrow(try VehicleCoordinate(json: .object(["vin": .string(vin), "location": point]), expectedVIN: vin))
        XCTAssertThrowsError(try VehicleCoordinate(json: .object(["vin": .string("LBBBBBBBBBBBBBBBB"), "location": point]), expectedVIN: vin))
        XCTAssertThrowsError(try VehicleCoordinate(json: .object(["vin": .string(vin), "location": .object(["vin": .string("LBBBBBBBBBBBBBBBB"), "lat": .number(31), "lon": .number(121)])]), expectedVIN: vin))
    }
}
