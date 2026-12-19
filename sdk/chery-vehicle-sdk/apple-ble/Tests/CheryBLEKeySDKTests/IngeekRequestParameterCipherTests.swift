import XCTest
@testable import CheryBLEKeySDK
final class IngeekRequestParameterCipherTests: XCTestCase {
    let key = Data(0..<16) // Disposable public fixture, NOT the SDK or vehicle key.
    func testIndependentAESPKCS7Vectors() throws {
        let cipher = try IngeekRequestParameterCipher(fixedAPKTransportKey:key)
        let cases = [("","954f64f2e4e86e9eee82d20216684899"),
                     ("0123456789abcdef","281567ab2f4cf0d73d3198225b8b83938e0d4fe286966ba47afeab038d2e3acc"),
                     ("{\"scope\":\"synthetic\",\"name\":\"蓝牙\"}","22493a074e00510d57fb4c1b1306631c982a17d400758be4bd13d465476ed05ba7f57b3531cef15ae32e9316f44195cf")]
        for (text,expected) in cases {
            XCTAssertEqual(try cipher.encryptUTF8(Data(text.utf8)),expected)
            XCTAssertEqual(try cipher.decryptUTF8(expected),Data(text.utf8))
        }
    }
    func testExplicitProtectionComposesWithSharedKeyDraft() throws {
        let cipher = try IngeekRequestParameterCipher(fixedAPKTransportKey:key)
        let identity = try IngeekSharedKeyLoadDraft.TargetIdentity(deviceID:"synthetic-device",taUUID:"synthetic-ta",teeUUID:"synthetic-tee",system:"synthetic-os",model:"synthetic-model",brand:"synthetic-brand")
        let draft = try IngeekSharedKeyLoadDraft(grantedKeyID:"synthetic-grant",target:identity)
        let envelope = try draft.encodedEnvelope(protect:cipher.encryptUTF8)
        let outer = try XCTUnwrap(JSONSerialization.jsonObject(with:envelope) as? [String:Any])
        let protected = try XCTUnwrap(outer["parameters"] as? String)
        let clear = try cipher.decryptUTF8(protected)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:clear) as? [String:String])
        XCTAssertEqual(body["deviceId"],"synthetic-device")
        XCTAssertEqual(body["keyId"],"synthetic-grant")
        XCTAssertEqual(outer["operation"] as? String,"20")
        XCTAssertFalse(String(decoding:envelope,as:UTF8.self).contains("synthetic-device"))
    }
    func testInvalidPaddingAndEncodingFailWithoutPlaintextFallback() throws {
        let cipher = try IngeekRequestParameterCipher(fixedAPKTransportKey:key)
        XCTAssertThrowsError(try IngeekRequestParameterCipher(fixedAPKTransportKey:Data(repeating:0,count:32)))
        XCTAssertThrowsError(try cipher.encryptUTF8(Data([0xff])))
        XCTAssertThrowsError(try cipher.encryptUTF8(Data(repeating:65,count:16369)))
        for text in ["","xyz",String(repeating:"z",count:32),"0123"] {XCTAssertThrowsError(try cipher.decryptUTF8(text))}
        let invalidPaddingBlock = try IngeekAES.crypt(key:key,input:Data(repeating:0,count:16),iv:Data(repeating:0,count:16)).map {String(format:"%02x",$0)}.joined()
        XCTAssertThrowsError(try cipher.decryptUTF8(invalidPaddingBlock))
        XCTAssertFalse(cipher.description.contains(key.base64EncodedString()))
    }
}
