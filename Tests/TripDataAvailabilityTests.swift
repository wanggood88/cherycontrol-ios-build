import XCTest
@testable import CheryCore

final class TripDataAvailabilityTests: XCTestCase {
    func testDTSPReadQueriesDoNotExposeUnsupportedHistoricalEndpoints() throws {
        let dtsp = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "合成车辆", platform: "1")
        let keys = VehicleDataLibrary.keys(for: dtsp)
        XCTAssertTrue(["driveState", "driveLast", "driveDetail"].allSatisfy(keys.contains))
        XCTAssertFalse(keys.contains("driveRecords"))
        XCTAssertFalse(keys.contains("driveDay"))
        let ntsp = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "合成车辆", platform: "0")
        XCTAssertTrue(VehicleDataLibrary.keys(for: ntsp).contains("driveDay"))
    }
}
