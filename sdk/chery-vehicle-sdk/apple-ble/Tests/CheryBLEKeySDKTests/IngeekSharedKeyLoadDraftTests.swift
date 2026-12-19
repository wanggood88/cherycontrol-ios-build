import XCTest
@testable import CheryBLEKeySDK
final class IngeekSharedKeyLoadDraftTests: XCTestCase {
    func identity() throws -> IngeekSharedKeyLoadDraft.TargetIdentity {
        try .init(deviceID:"synthetic-watch-id",taUUID:"synthetic-ta",teeUUID:"synthetic-tee",system:"watchOS-synthetic",model:"synthetic-model",brand:"synthetic-brand")
    }
    func testIndependentIdentityAndGrantedKeyGoThroughExplicitProtection() throws {
        let target = try identity()
        let draft = try IngeekSharedKeyLoadDraft(grantedKeyID:"granted-synthetic-key",target:target)
        var calls = 0
        let envelope = try draft.encodedEnvelope {plain in
            calls += 1
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with:plain) as? [String:String])
            XCTAssertEqual(body["deviceId"],"synthetic-watch-id")
            XCTAssertEqual(body["taUUID"],"synthetic-ta")
            XCTAssertEqual(body["teeUUID"],"synthetic-tee")
            XCTAssertEqual(body["keyId"],"granted-synthetic-key")
            XCTAssertNil(body["authCode"])
            return "synthetic-protected-value"
        }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:envelope) as? [String:Any])
        XCTAssertEqual(body["operation"] as? String,"20")
        XCTAssertEqual(body["parameters"] as? String,"synthetic-protected-value")
        let publicData = try XCTUnwrap(body["publicData"] as? [String:String])
        XCTAssertEqual(publicData["keyId"],"granted-synthetic-key")
        XCTAssertEqual(publicData["authCode"],"0000")
        XCTAssertEqual(calls,1)
        XCTAssertFalse(String(decoding:envelope,as:UTF8.self).contains("synthetic-watch-id"))
        XCTAssertFalse(draft.description.contains("granted-synthetic-key"))
        XCTAssertFalse(target.description.contains("synthetic-watch-id"))
    }
    func testNoEmptyIdentityOrPlaintextFallback() throws {
        XCTAssertThrowsError(try IngeekSharedKeyLoadDraft.TargetIdentity(deviceID:" ",taUUID:"ta",teeUUID:"tee",system:"os",model:"model",brand:"brand"))
        let target = try identity()
        XCTAssertThrowsError(try IngeekSharedKeyLoadDraft(grantedKeyID:"",target:target))
        let draft = try IngeekSharedKeyLoadDraft(grantedKeyID:"synthetic",target:target)
        XCTAssertThrowsError(try draft.encodedEnvelope {_ in ""})
        XCTAssertThrowsError(try draft.encodedEnvelope {String(decoding:$0,as:UTF8.self)})
    }
}
