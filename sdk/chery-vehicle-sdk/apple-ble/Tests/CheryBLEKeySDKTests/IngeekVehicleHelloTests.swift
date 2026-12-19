import XCTest
@testable import CheryBLEKeySDK
final class IngeekVehicleHelloTests: XCTestCase {
    private func hello(lite: Bool = false) -> Data {
        var bytes = Data(repeating: 0, count: lite ? 31 : 30)
        bytes[2] = lite ? 9 : 1 // attribute sync and optional lite-auth bit, big endian
        bytes[4] = 2; bytes[5] = 1; bytes[6] = 3; bytes[17] = 0x12; bytes[18] = 4; bytes[11] = 1; bytes[12] = 4
        bytes[19] = 7; bytes[20] = 2; bytes[21] = 4; bytes[22] = 3
        bytes[23] = 0x31; bytes[24] = 0x42; bytes[25] = 5
        if lite { bytes[30] = 6 }
        return bytes
    }
    func testNormalizedResponseOffsetsAndOpaqueNibbles() throws {
        let body = Data([0, 7, 0xff, 0, 90, 0, 0xaa, 0xbb]) + hello()
        let packet = try IngeekBLEFrame.wholeMessage(messageID: 0x90, unicode: 0xa1, serial: 800, payload: body).encodeWholeMessage()
        var assembler = IngeekBLEResponseAssembler()
        let response = try XCTUnwrap(assembler.observe(packet))
        let info = try IngeekVehicleHello(response: response)
        XCTAssertEqual(info.raw, hello())
        XCTAssertTrue(info.syncAttributes); XCTAssertFalse(info.syncLiteAuth)
        XCTAssertEqual(info.securityKit, 2)
        XCTAssertEqual(info.communicationMajor, 1); XCTAssertEqual(info.communicationMinor, 3)
        XCTAssertEqual(info.locationAlgorithmMajor, 18); XCTAssertEqual(info.locationAlgorithmMinor, 4)
        XCTAssertEqual(info.calibrationBrand, 2)
        XCTAssertEqual(info.advertisingType, 1); XCTAssertEqual(info.locationType, 3)
        XCTAssertEqual(info.personalizationType, 2); XCTAssertEqual(info.syncLoginInfoType, 4)
        XCTAssertEqual(info.deviceType, 7); XCTAssertEqual(info.slaveModuleCount, 4)
        XCTAssertEqual(info.availableSlaveModuleCount, 3); XCTAssertEqual(info.rtcCalibrationType, 5)
        XCTAssertNil(info.vehicleAuthType)
        // Unknown values remain observations; no automatic compatibility or backend selection.
        var unknown = hello(); unknown[23] = 0xff
        let preserved = try IngeekVehicleHello(vehicleHello: unknown)
        XCTAssertEqual(preserved.advertisingType, 15); XCTAssertEqual(preserved.locationType, 15)
    }
    func testLengthBudgetAndOptionalAuthByte() throws {
        let complete = hello()
        for count in 0..<30 { XCTAssertThrowsError(try IngeekVehicleHello(vehicleHello: complete.prefix(count))) }
        let lite = hello(lite: true)
        XCTAssertThrowsError(try IngeekVehicleHello(vehicleHello: lite.prefix(30)))
        let info = try IngeekVehicleHello(vehicleHello: lite)
        XCTAssertTrue(info.syncLiteAuth); XCTAssertEqual(info.vehicleAuthType, 6)
        XCTAssertThrowsError(try IngeekVehicleHello(vehicleHello: Data(repeating: 0, count: 1025)))
    }
    func testPeerErrorIsNotInformationSuccess() throws {
        let packet = try IngeekBLEFrame.wholeMessage(messageID: 0x90, unicode: 0xa1, serial: 800,
            payload: Data([0, 7, 0xff, 0, 0, 8, 0, 0]) + hello()).encodeWholeMessage()
        var assembler = IngeekBLEResponseAssembler()
        let response = try XCTUnwrap(assembler.observe(packet))
        XCTAssertThrowsError(try IngeekVehicleHello(response: response))
    }
}
