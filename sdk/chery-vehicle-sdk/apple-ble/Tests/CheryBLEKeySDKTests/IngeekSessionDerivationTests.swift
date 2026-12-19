import XCTest
@testable import CheryBLEKeySDK
final class IngeekSessionDerivationTests: XCTestCase {
    private func hex(_ text: String) -> Data {
        let a = Array(text.utf8)
        return Data(stride(from: 0, to: a.count, by: 2).map { UInt8(String(bytes: a[$0...$0+1], encoding: .utf8)!, radix: 16)! })
    }
    func testNativeKeyAndCounterVectors() throws {
        do {
            let session = try IngeekSessionDerivation.deriveSession(decryptedReply: hex("070a0d101316191c0306090c0f1215181b1e2124272a2d302225282b2e313437909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf80000000000000000000000000000000"), challenge: hex("070a0d101316191c0306090c0f1215181b1e2124272a2d30"), localNonce: hex("2225282b2e313437"), localMaterial: hex("3d404346494c4f5255585b5e6164676a6d707376797c7f8285888b8e9194979a"), keyBytes: 16)
            XCTAssertEqual(session.key, hex("362adba4501f7d5f27f87233bdfa3877"))
            XCTAssertEqual(session.initialCounterSeed, hex("2225282b2e313437070a0d101316191c"))
        }
        do {
            let session = try IngeekSessionDerivation.deriveSession(decryptedReply: hex("070a0d101316191c0306090c0f1215181b1e2124272a2d302225282b2e313437909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf80000000000000000000000000000000"), challenge: hex("070a0d101316191c0306090c0f1215181b1e2124272a2d30"), localNonce: hex("2225282b2e313437"), localMaterial: hex("3d404346494c4f5255585b5e6164676a6d707376797c7f8285888b8e9194979a"), keyBytes: 32)
            XCTAssertEqual(session.key, hex("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"))
            XCTAssertEqual(session.initialCounterSeed, hex("2225282b2e313437070a0d101316191c"))
        }
        XCTAssertThrowsError(try IngeekSessionDerivation.deriveSession(decryptedReply: Data(), challenge: Data(), localNonce: Data(), localMaterial: Data(), keyBytes: 24))
    }
    func testNativeRequestVector() throws {
        let challenge = hex("101112131415161718191a1b1c1d1e1f2021222324252627")
        let nonce = hex("4041424344454647")
        let local = hex("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f")
        XCTAssertEqual(try IngeekSessionDerivation.requestPlaintext(challenge: challenge, localNonce: nonce, localMaterial: local), hex("101112131415161718191a1b1c1d1e1f20212223242526274041424344454647606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f80000000000000000000000000000000"))
        XCTAssertThrowsError(try IngeekSessionDerivation.requestPlaintext(challenge: challenge.dropLast(), localNonce: nonce, localMaterial: local))
        XCTAssertThrowsError(try IngeekSessionDerivation.requestPlaintext(challenge: challenge, localNonce: nonce.dropLast(), localMaterial: local))
        XCTAssertThrowsError(try IngeekSessionDerivation.requestPlaintext(challenge: challenge, localNonce: nonce, localMaterial: local.dropLast()))
    }
    func testNativeKDFVectorAndNonceRejection() throws {
        let reply = hex("070a0d101316191c0306090c0f1215181b1e2124272a2d302225282b2e313437909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf80000000000000000000000000000000")
        let local = hex("3d404346494c4f5255585b5e6164676a6d707376797c7f8285888b8e9194979a")
        func derive(_ packet: Data) throws -> Data {
            try IngeekSessionDerivation.verifyAndDerive(decryptedReply: packet,
                expectedFirstNonce: Data(reply[0..<8]), expectedBinding: Data(reply[8..<24]),
                expectedSecondNonce: Data(reply[24..<32]), localMaterial: local)
        }
        XCTAssertEqual(try derive(reply), hex("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"))
        for offset in 0..<32 {
            var changed = reply; changed[offset] ^= 1
            XCTAssertThrowsError(try derive(changed))
        }
        XCTAssertThrowsError(try derive(reply.dropLast()))
        XCTAssertThrowsError(try IngeekSessionDerivation.verifyAndDerive(decryptedReply: reply,
            expectedFirstNonce: Data(), expectedBinding: Data(reply[8..<24]),
            expectedSecondNonce: Data(reply[24..<32]), localMaterial: local))
    }
}
