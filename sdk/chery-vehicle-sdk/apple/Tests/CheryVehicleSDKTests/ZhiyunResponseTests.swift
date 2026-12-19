import XCTest
@testable import CheryVehicleSDK
final class ZhiyunResponseTests: XCTestCase {
  func testSharedVectors() throws {
    let url = Bundle.module.url(forResource: "zhiyun_response_vectors", withExtension: "json")!
    let f = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    for r in f["state_cases"].array! { XCTAssertEqual(ZhiyunResponses.state(r["raw"]), r["expected"], r["name"].text) }
    for r in f["receipt_cases"].array! {
      let status: ZhiyunReceiptStatus
      switch r["legacy_status"].text {
      case "succeeded": status = .succeeded
      case "failed": status = .failed
      case "requires_vehicle_confirmation": status = .requiresVehicleConfirmation
      default: status = .pending
      }
      let receipt = ZhiyunReceipt(ticket: .init(vin: "LAAAAAAAAAAAAAAAA", sequence: "fixture", instruction: "1104"), status: status, result: r["result"].text, message: r["message"].text, state: r["raw"])
      XCTAssertEqual(receipt.normalized, r["expected"])
    }
  }
  func testNormalizedQueryAndError() async throws {
    let h = FakeHTTP([.init(status: 200, body: #"{"resultCode":"0200","data":{"vin":"LAAAAAAAAAAAAAAAA","airState":"1"}}"#)])
    let c = ZhiyunClient(session: .init(deviceID: "own-device", globalID: "fixture"), transport: h)
    let s = try await c.normalizedVehicleState(vin: "LAAAAAAAAAAAAAAAA")
    XCTAssertEqual(s["air"].text,"on"); XCTAssertEqual(s["vin"],.null)
    let e = ZhiyunError.service(code: "0838", message: "无操作权限").normalized
    XCTAssertEqual(e["code"].text,"0838"); XCTAssertEqual(e["automatic_retry"],.bool(false))
  }
}
