import XCTest
@testable import CheryBLEKeySDK
final class IngeekPostAuthenticationPayloadTests: XCTestCase {
    func testFixedLoginOffsetsAndPackedFlags() throws {
        let bytes=try IngeekPostAuthenticationPayload.loginV0(phone:"10000000000",userType:2,permission:3,
            brandUTF8:Data("Synthetic".utf8),modelUTF8:Data("Test".utf8),calibration:Data([0x81,0x82]),tokenUTF8:Data("1234".utf8),
            taSDKVersion:Data([0x12,0x34]),taVersion:Data([0x56,0x78]),sdkVersion:Data([3,0]))
        XCTAssertEqual(bytes.count,74);XCTAssertEqual(bytes.prefix(2),Data([0x54,72]))
        let body=Data(bytes.dropFirst(2))
        XCTAssertEqual(body.prefix(11),Data("10000000000".utf8));XCTAssertEqual(body[11],0x23)
        XCTAssertEqual(body[12..<28],Data("Synthetic".utf8)+Data(repeating:0,count:7))
        XCTAssertEqual(body[28..<52],Data("Test".utf8)+Data(repeating:0,count:20))
        XCTAssertEqual(body[52..<62],Data([0x81,0x82])+Data(repeating:0,count:8))
        XCTAssertEqual(body[62..<66],Data("1234".utf8))
        XCTAssertEqual(body.suffix(6),Data([0x12,0x34,0x56,0x78,3,0]))
        XCTAssertEqual(IngeekPostAuthenticationPayload.personalization(profileByte:0xa5),Data([0x52,1,0xa5]))
    }
    func testVariableLayoutBoundsAndSessionCipherRoundTrip() throws {
        func draft(_ length:Int) throws -> Data {
            try IngeekPostAuthenticationPayload.loginV1(phone:"10000000000",userType:1,permission:0,
                brandUTF8:Data(),modelUTF8:Data(),calibration:Data(repeating:0x5a,count:length),tokenUTF8:Data("12".utf8))
        }
        let payload=try draft(181)
        XCTAssertEqual(payload.count,239);XCTAssertEqual(payload.prefix(2),Data([0x54,237]))
        XCTAssertEqual(payload.suffix(4),Data([49,50,0,0]))
        XCTAssertThrowsError(try draft(182));XCTAssertThrowsError(try draft(0))
        let key=Data(repeating:0x33,count:16),counter=Data(repeating:0,count:16)
        let cipher=try IngeekSessionCipher(key:key,transmitCounter:counter)
        let packet=try cipher.seal(payload)
        XCTAssertEqual(try cipher.open(packet,counter:cipher.transmitCounter),payload)
    }
    func testRejectsAmbiguousAccountFlagsAndTruncation() throws {
        func draft(_ phone:String="10000000000",_ type:UInt8=1,_ permission:UInt8=1,_ brand:Int=16) throws -> Data {
            try IngeekPostAuthenticationPayload.loginV1(phone:phone,userType:type,permission:permission,
                brandUTF8:Data(repeating:65,count:brand),modelUTF8:Data(),calibration:Data([0]),tokenUTF8:Data())
        }
        XCTAssertThrowsError(try draft("1000000000x"));XCTAssertThrowsError(try draft("100000000000"))
        XCTAssertThrowsError(try draft("10000000000",16));XCTAssertThrowsError(try draft("10000000000",1,16))
        XCTAssertThrowsError(try draft("10000000000",1,1,17))
    }
}
