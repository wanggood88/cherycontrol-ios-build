import XCTest
@testable import CheryVehicleSDK
final class VehicleCapabilityTests: XCTestCase {
  func testSharedVectors() throws {
    let url = Bundle.module.url(forResource: "vehicle_capability_vectors", withExtension: "json")!
    let f = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    func boolean(_ v: JSON) -> Bool? { if case .bool(let b) = v { return b }; return nil }
    for row in f["path_cases"].array! {
      XCTAssertEqual(try VehicleCapabilities.zhiyunPermission(row["body"], path: row["path"].array!.map(\.text)), boolean(row["expected"]))
    }
    for row in f["listed_cases"].array! {
      XCTAssertEqual(try VehicleCapabilities.cheryPermissionListed(row["body"], id: row["id"].text), boolean(row["expected"]))
    }
    for row in f["profile_cases"].array! {
      XCTAssertEqual(try VehicleCapabilities.profile(row["vehicle"], protocolName: row["protocol"].text, permissions: row["permissions"]), row["expected"])
    }
    XCTAssertThrowsError(try VehicleCapabilities.zhiyunPermission(.object([:]), path: []))
  }
  func testPermissionWireAndMetadata() async throws {
    for flag: JSON in [.null, .string("1"), .number(0), .bool(false)] {
      let car: JSON = .object(["vin": .string("LAAAAAAAAAAAAAAAA"), "isBluetoothAuth": flag])
      let cars: JSON = .object(["resultCode": .string("0200"), "data": .object(["vehicleList": .array([car])])])
      let h = FakeHTTP([.init(status: 200, body: try cars.compact()), .init(status: 200, body: #"{"resultCode":"0200","data":{}}"#)])
      let c = ZhiyunClient(session: .init(deviceID: "own-device", globalID: "fixture"), transport: h)
      _ = try await c.permissions(vin: "LAAAAAAAAAAAAAAAA")
      let wire = try JSON.parse(await h.body(1)!)
      XCTAssertEqual(wire["serviceType"].text,"972")
      if flag == .string("1") { XCTAssertEqual(wire["data"]["isBluetoothAuth"],.string("1")) }
      else if flag == .number(0) { XCTAssertEqual(wire["data"]["isBluetoothAuth"],.string("0")) }
      else { XCTAssertNil(wire["data"].object?["isBluetoothAuth"]) }
      let count = await h.count(); XCTAssertEqual(count,2)
    }
  }
  func testPermissionInvalidAndRejected() async throws {
    let h = FakeHTTP([])
    let c = ZhiyunClient(session: .init(deviceID: "own-device", globalID: "fixture"), transport: h)
    do { _ = try await c.permissions(vin: ""); XCTFail() } catch CheryError.invalidInput {}
    let count = await h.count(); XCTAssertEqual(count,0)
    let hh = FakeHTTP([.init(status:200,body:#"{"resultCode":"0200","data":{"vehicleList":[{"vin":"LAAAAAAAAAAAAAAAA"}]}}"#), .init(status:200,body:#"{"resultCode":"0406","resultMsg":"relogin"}"#)])
    let cc = ZhiyunClient(session: .init(deviceID:"own-device",globalID:"fixture"),transport:hh)
    do { _ = try await cc.permissions(vin:"LAAAAAAAAAAAAAAAA");XCTFail() } catch ZhiyunError.service(let code,_) {XCTAssertEqual(code,"0406")}
    let calls = await hh.count(); XCTAssertEqual(calls,2)
  }
}
