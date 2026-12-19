import XCTest
@testable import CheryCore
final class HomeStateCacheTests: XCTestCase {
 func testDisplayCacheIsProviderIsolatedAndNeverRestoresLocks() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let cache = HomeStateCache(provider: "qq", directory: dir)
  let car = try Vehicle(vin: "LVTDEMA1234567890", name: "Test", platform: "qq")
  var state = VehicleSnapshot.empty; state.fuelPercent = "0"; state.odometerKm = "123"; state.isLocked = true
  cache.save(car: car, snapshot: state)
  let result = try XCTUnwrap(cache.load())
  XCTAssertEqual(result.0.controlID, car.controlID); XCTAssertEqual(result.1.fuelPercent,"0")
  XCTAssertNil(result.1.isLocked); XCTAssertNotNil(result.1.freshnessNotice)
  XCTAssertNil(HomeStateCache(provider: "chery", directory: dir).load())
  cache.clear(); XCTAssertNil(cache.load())
 }
}
