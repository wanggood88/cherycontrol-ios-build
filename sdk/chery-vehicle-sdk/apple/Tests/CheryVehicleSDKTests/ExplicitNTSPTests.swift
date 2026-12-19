import XCTest
@testable import CheryVehicleSDK

final class ExplicitNTSPTests: XCTestCase {
  let vin = "LAAAAAAAAAAAAAAAA"
  func client(_ h: FakeHTTP) async throws -> CheryClient {
    let c = try CheryClient(config: .bundled(), transport: h)
    var s = Session()
    s.sdk = ["sdk_token": .string("synthetic-sdk"), "userId": .string("synthetic-user")]
    try await c.importSession(s)
    return c
  }
  func testStateWithoutVehicleList() async throws {
    let h = FakeHTTP([HTTPResponse(status: 200, body: "{\"code\":\"000000\",\"body\":{\"vin\":\"\(vin)\",\"electricitySurplus\":\"41\"}}")])
    let c = try await client(h)
    let value = try await c.readNtspState(vin: vin)
    XCTAssertEqual(value["electricitySurplus"], .string("41"))
    let count = await h.count(), path = await h.path(0)
    let body = try JSON.parse(await h.body(0)!)
    XCTAssertEqual(count, 1)
    XCTAssertEqual(path, "/asd/v1/rt/data")
    XCTAssertEqual(body, .object(["vin": .string(vin)]))
  }
  func testInvalidInputsDoNotSend() async throws {
    let h = FakeHTTP([]), c = try await client(h)
    for bad in ["", vin.lowercased(), String(repeating: "I", count: 17), vin + "\n"] {
      do { _ = try await c.readNtspState(vin: bad); XCTFail() }
      catch CheryError.invalidInput {}
    }
    do { _ = try await c.queryNtspVehicle(vin: vin, path: "/asd/v1/vehicle/control/lock"); XCTFail() }
    catch CheryError.unsupported {}
    do { _ = try await c.queryNtspVehicle(vin: vin, path: "/asd/v1/rt/data", params: ["vin": .string("other")]); XCTFail() }
    catch CheryError.invalidInput {}
    let count = await h.count(); XCTAssertEqual(count, 0)
  }
  func testResponseVINMustMatch() async throws {
    let h = FakeHTTP([HTTPResponse(status: 200, body: "{\"code\":\"000000\",\"body\":{\"vin\":\"other\"}}")])
    let c = try await client(h)
    do { _ = try await c.readNtspState(vin: vin); XCTFail() }
    catch CheryError.protocolError {}
    let count = await h.count(); XCTAssertEqual(count, 1)
  }
  func testServerDenialRemainsAnError() async throws {
    let h = FakeHTTP([HTTPResponse(status: 200, body: "{\"code\":\"A00088\",\"msg\":\"not bound\"}")])
    let c = try await client(h)
    do { _ = try await c.queryNtspVehicle(vin: vin, path: "/asd/v1/vehicle/drive/record/last"); XCTFail() }
    catch CheryError.business(let code) { XCTAssertEqual(code, "A00088") }
    let count = await h.count(); XCTAssertEqual(count, 1)
  }
}
