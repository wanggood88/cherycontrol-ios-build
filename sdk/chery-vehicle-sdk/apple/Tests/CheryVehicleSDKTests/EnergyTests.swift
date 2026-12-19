import XCTest
@testable import CheryVehicleSDK
final class EnergyTests: XCTestCase {
  func testSharedVectors() throws {
    let url = Bundle.module.url(forResource: "energy_vectors", withExtension: "json")!
    let rows = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))["cases"].array!
    for row in rows {
      let state = row["state"]
      let e = state.energy
      XCTAssertEqual(JSON.object(e.values), row["expected"], row["name"].text)
      let encoded = try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(e))
      XCTAssertEqual(encoded, row["expected"])
      XCTAssertEqual(state, row["state"])
    }
  }
  func testNonfiniteAndZero() {
    for n in [Double.nan, Double.infinity, -Double.infinity] {
      XCTAssertNil(JSON.object(["electricitySurplus": .number(n)]).energy.batteryPercent)
    }
    XCTAssertEqual(JSON.object(["electricitySurplus": .string("0")]).energy.batteryPercent, 0)
  }
}
