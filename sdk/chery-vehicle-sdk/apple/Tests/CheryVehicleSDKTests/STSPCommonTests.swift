import XCTest
@testable import CheryVehicleSDK
final class STSPCommonTests: XCTestCase {
  func testProfileUsesSTSPList() throws {
    let p=try VehicleCapabilities.profile(.object(["platform":.number(2)]),protocolName:"chery",permissions:try JSON.parse("{\"funs\":[{\"cmdCode\":\"00717\"}]}"))
    XCTAssertEqual(p["electric_tailgate_control_listed"],.bool(true));XCTAssertEqual(p["electric_tailgate_open_authorized"],.null)
  }
  func testSharedContract() throws {
    let f=try JSON.parse(String(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("stsp_common_vectors.json")))
    for c in f["controls"].array! {XCTAssertEqual(try STSP.control(c["action"].text,params:c["params"].object!)["command"],c["command"])}
    for c in f["invalid"].array! {XCTAssertThrowsError(try STSP.control(c["action"].text,params:c["params"].object!))}
    for (i,body) in f["capabilities"].array!.enumerated() {
      let view=VehicleCapabilities.stspControls(body)["controls"]
      XCTAssertEqual(view["lock"]["service_listed"],i==0 ? .bool(true):.null)
      XCTAssertEqual(view["air"]["service_listed"],i==0 ? .bool(false):.null)
      XCTAssertEqual(view["sunroof"]["service_listed"],i==0 ? .bool(false) : .null)
      for row in view.object!.values {XCTAssertEqual(row["account_authorized"],.null);XCTAssertEqual(row["hardware"],.null);XCTAssertEqual(row["executable"],.null)}
    }
  }
}
