import XCTest
@testable import CheryVehicleSDK

final class SeatControlTests: XCTestCase {
  func testDTSPUsesAirRouteWithoutAirSwitch() throws {
    let (path,body) = try DTSP.command("seat", ["mSeatHeating":.string("2"),"pSeatAiry":.string("0"),"times":.number(10)])
    XCTAssertTrue(path.hasSuffix("/airState"))
    XCTAssertEqual(body,["airType":.number(1),"airState":.number(1),"airTemperature":.string("22.0"),"airTime":.string("15"),"dSeatHeatingState":.string("2"),"pSeatVentilateState":.string("0")])
    let off = try DTSP.command("seat", ["mSeatHeating":.string("0")])
    XCTAssertEqual(off.1["airState"], .number(0))
    XCTAssertEqual(off.1["dSeatHeatingState"], .string("0"))
  }
  func testSTSPOffDoesNotTurnOffOtherSeats() throws {
    let body = try STSP.control("seat",params:["mSeatHeating":.string("0")])
    XCTAssertEqual(body["command"]!["value"],.number(1))
    XCTAssertEqual(body["command"]!["extCmd"],.array([.object(["code":.string("LEFTHEAT"),"value":.number(8)])]))
    let all = Dictionary(uniqueKeysWithValues:SeatControl.heating.map { ($0.0,JSON.string("0")) })
    let off = try STSP.control("seat",params:all)
    XCTAssertEqual(off["command"]!["value"],.number(2))
    XCTAssertEqual(off["command"]!["extCmd"],.null)
  }
  func testValidationRejectsLostIntent() throws {
    for params:[String:JSON] in [[:],["times":.number(10)],["mSeatHeating":.string("4")],["mSeatHeating":.string("1"),"mSeatAiry":.string("1")],["blSeatAiry":.string("1")],["mSeatAiry":.string("1"),"times":.number(10)]] {
      XCTAssertThrowsError(try STSP.control("seat",params:params))
    }
    XCTAssertThrowsError(try DTSP.command("seat",["thrLeftSeatHeating":.string("1")]))
    XCTAssertNoThrow(try ControlCatalog.prepare("seat",["thrLeftSeatHeating":.string("4")]))
    XCTAssertThrowsError(try ControlCatalog.prepare("seat",[:]))
  }
}
