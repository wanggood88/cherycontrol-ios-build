import XCTest
@testable import CheryVehicleSDK
final class CheryFeaturesTests:XCTestCase {
 func testSharedEvidence()throws {
  let path=Bundle.module.url(forResource:"vehicle_capability_vectors",withExtension:"json")!;let data=try JSON.parse(String(contentsOf:path,encoding:.utf8))
  for row in data["chery_feature_cases"].array! {let before=try row.compact();let result=try VehicleCapabilities.cheryFeatures(row["vehicle"],permissions:row["permissions"])
   for (path,expected) in row["expected_paths"].object! {var actual=result;for key in path.split(separator:"."){actual=actual[String(key)]};XCTAssertEqual(actual,expected,row["name"].text+" "+path)}
   XCTAssertEqual(try row.compact(),before);XCTAssertFalse(try result.compact().contains("synthetic-address"))
  }
  XCTAssertEqual(VehicleCapabilities.stspControls(try JSON.parse(#"{"funs":[{"cmdCode":"00714"}]}"#))["controls"]["sunroof"]["service_listed"],.bool(true))
 }
}
