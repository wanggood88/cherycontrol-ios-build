import XCTest
@testable import CheryVehicleSDK
final class STSPFeatureTests:XCTestCase {
  func testSharedVectors() throws {
    let url=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("stsp_feature_vectors.json")
    let fixture=try JSON.parse(String(contentsOf:url))
    for c in fixture["valid"].array! {XCTAssertEqual(try STSPFeatures.command(c["feature"].text,parameters:c["params"].object!),c["command"])}
    for c in fixture["invalid"].array! {XCTAssertThrowsError(try STSPFeatures.command(c["feature"].text,parameters:c["params"].object!))}
  }
}
