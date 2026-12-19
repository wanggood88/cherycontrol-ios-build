import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class FuelConsumptionTests: XCTestCase {
    func testReportedAverageFuelAndMissingValues() {
        XCTAssertEqual(VehicleSnapshot(from: .object(["averageFuel": .string("8.4")])).averageFuelConsumption, "8.4")
        XCTAssertEqual(VehicleSnapshot(from: .object(["averageFuel": .number(0)])).averageFuelConsumption, "0")
        for raw in ["65535", "-1", "NaN", "inf", "", "not-a-number"] {
            XCTAssertEqual(VehicleSnapshot(from: .object(["averageFuel": .string(raw)])).averageFuelConsumption, "—")
        }
        XCTAssertEqual(VehicleSnapshot(from: .object(["afterAddOilAverageEnergy": .number(8.4)])).averageFuelConsumption, "—")
        XCTAssertEqual(VehicleSnapshot.empty.averageFuelConsumption, "—")
    }
}
