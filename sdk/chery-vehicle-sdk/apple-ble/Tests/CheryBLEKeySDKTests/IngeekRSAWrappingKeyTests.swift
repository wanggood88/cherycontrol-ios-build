import XCTest
import Security
@testable import CheryBLEKeySDK
final class IngeekRSAWrappingKeyTests: XCTestCase {
    private func data(_ text: String) -> Data {
        let bytes = Array(text.utf8)
        return Data(stride(from: 0, to: bytes.count, by: 2).map { UInt8(String(bytes: bytes[$0...$0+1], encoding: .utf8)!, radix: 16)! })
    }
    // DISPOSABLE PUBLIC TEST FIXTURE. Never a user's app/account/vehicle key.
    private func fixture() throws -> IngeekRSAWrappingKey {
        let der = data("308204a20201000282010100a08e49e7e13243bf17985550cae1fcddc3815bd610885db54eee77486a17cd0c63c7c241972f952fa7d6ad98e9480d27ff89f6834eefbd283fec3060194e738e81f01ae03f2af3f8ebebbb5cb2951fed8ba6796f4ccc052453fdb45964066af7389d1f29225e8035c7ea51f901860bc1725d4dc818867566660e198c33926d5f0aba7c90d2032b89df93fb9992c4c64e579d06302f6e32bd744e87d87c0ee87cb5140c60efe53c4c1013e74cb810afb41a34cc5a5873291de41ae4359d6469100dd519c594ccb40f29f46990e8ead447fb47080d316ab7b82907439938d6ff29d5d4de718a658d40d6c4c783068e52d90d67296eca79b0ea51c3f0b5f439e19d02030100010282010008d49a9afec7497396a421b91e577c9563ddd703b8880f835bd280cc024dc9d0cf221afc8988abef618f4c9ff6e0a81c9590ec767f5e6f2c6a0b9f038210cf093cfb4c371e324a15dc3fec5fa650ce5f3dc98baf43ed8ab0db4fbe5e1642c61a4fca507eee2d7d66b7d69ae8939d604324fb9dbe0e1f4310bd37344f823ca0f83d6ccbb3def5461094cb3ce1631f9b2ffcb9d7c975637a1103b97d0ded59c8ac25329d738bc4f6fbb80525fe86350f048572710f4fbee3ac2efb099fbbd713bed913de71862aa1a0a67d287d7be1fb056698ad9d0004f4ec8c99ca6ec5de371ddaaa3114366b08abd1a286b997235bb938500ae30ec5cd67635a25b4e918576102818100cd3366fe76d23a35fc84a48b94766750392d5555cc09dab071e42760b4e2b5a6cd7c652df1b58fec4657e9760488111f8a329ae32b06f85ee61c07594e5f0490eec960cb83372e195cec052dc074aa722060b3f6b50462c58306936394affae6bf5bbda4c09bc7fe02f68e932b9c2e81288699786a30414bd2ade5a374790f1102818100c84d82f843088783c41b66c6f884ae5a7d558dbf23831075fecb0dcdcaf51566ded6917d8cf9d209d9cb79313478050f53bfae29ab9d7340d87ae5541723d1ce256c224668ee359410df69eabfabaf82013f053d89eebbf71f00273d0aac8a2b73ef6f1bdf2f13db931d7e482e6697c8da3d9f79424a34689282197c561dc1cd0281805f775ca1627267f699e6b40ee42139eb8ece52773a181390274c782d7bba45bcb6b8faf1a7144b43276edb04b712feb467bd27662cac6f7ce71d7f25c35a5d6b784c64260a83ef8489409d202dfb9918c38b79ee7b44f116e6e0764dcbed1b93a2cf71a9669a932ecffe1952cae53c95865f28a366f3d04d10552b1322aaf7a10281807b4c6b709322eef847816e94d06a2c417ba16c6dda58558bacda2597267613448dab9b47a3be2c72efe476a7b95aa012bd44e2dab7cf6620e6a15005a170e5377685c7db7bc016af1c6bca713ca75c94345c2cc7a2de984a188529a243adce27cd67f8073a2d6a95e14b686eda5140e1dca5ce430071592d7df223ea0bc0a9890281802a4c7257d5845e62cca2dcce0ce152a5ea21a425c14def88d5f4b7c1946cc1f7bfa4fb8fcc32fc20e2890a3bc07d333248c437dc7c82bea8db1bcc581b4e298a9f18ea4df06b0e55952f321106c9bef9d00ca56629f953209cd511a58d7b1b0159456cbe9ce9f6211b68b7b1a6e3bb34e7588673d9b4ac6ca5b09de9e51f02bc")
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate, kSecAttrKeySizeInBits as String: 2048]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &error) else {
            throw error!.takeRetainedValue() as Error
        }
        return try IngeekRSAWrappingKey(privateKey: key)
    }
    func testIndependentPublicKeySPKI() throws {
        XCTAssertEqual(try fixture().publicKeySPKI(), data("30820122300d06092a864886f70d01010105000382010f003082010a0282010100a08e49e7e13243bf17985550cae1fcddc3815bd610885db54eee77486a17cd0c63c7c241972f952fa7d6ad98e9480d27ff89f6834eefbd283fec3060194e738e81f01ae03f2af3f8ebebbb5cb2951fed8ba6796f4ccc052453fdb45964066af7389d1f29225e8035c7ea51f901860bc1725d4dc818867566660e198c33926d5f0aba7c90d2032b89df93fb9992c4c64e579d06302f6e32bd744e87d87c0ee87cb5140c60efe53c4c1013e74cb810afb41a34cc5a5873291de41ae4359d6469100dd519c594ccb40f29f46990e8ead447fb47080d316ab7b82907439938d6ff29d5d4de718a658d40d6c4c783068e52d90d67296eca79b0ea51c3f0b5f439e19d0203010001"))
    }
    func testIndependentRSAAndAESGCMEnvelopeVectors() throws {
        let wrapping = try fixture()
        do {
            let envelope = try IngeekWrappedKeyEnvelope(der: data("308201420201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000410460ccd33f0a78d47e437141b2c43cfa90410c7bddcfc5b52662e99c7124a36de83da"))
            XCTAssertEqual(try wrapping.unwrap(envelope, profile: .sha1MGF1SHA1), data("010e1b2835424f5c697683909daab7c4"))
        }
        do {
            let envelope = try IngeekWrappedKeyEnvelope(der: data("308201520201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000420460ccd33f0a78d47e437141b2c43cfa952086cccf56940500121b6e570138726041033cc83335d5f84a1c733038e9dd1ff53"))
            XCTAssertEqual(try wrapping.unwrap(envelope, profile: .sha1MGF1SHA1), data("010e1b2835424f5c697683909daab7c4d1deebf805121f2c394653606d7a8794"))
        }
    }
    func testDownloadedMaterialBridge() throws {
        let wrapping = try fixture()
        do {
            let json = Data(#"{"vckInfo":"f00102","df":"e001","encKey":"000102030405060708090080010146308201420201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000410460ccd33f0a78d47e437141b2c43cfa90410c7bddcfc5b52662e99c7124a36de83da"}"#.utf8)
            let material = try IngeekDownloadedKeyMaterial(clearDownloadJSON: json)
            XCTAssertEqual(material.authenticationPayload, data("e001f00102"))
            XCTAssertEqual(material.keyBytes, 16)
            XCTAssertEqual(try material.unwrap(using: wrapping, profile: .sha1MGF1SHA1), data("010e1b2835424f5c697683909daab7c4"))
            var packet = data("000102030405060708090080010146308201420201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000410460ccd33f0a78d47e437141b2c43cfa90410c7bddcfc5b52662e99c7124a36de83da")
            var incompatible = packet
            incompatible[10] = material.keyBytes == 16 ? 1 : 0
            incompatible[11] = material.keyBytes == 16 ? 0 : 128
            let mismatch = try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: incompatible)
            XCTAssertThrowsError(try mismatch.unwrap(using: wrapping, profile: .sha1MGF1SHA1))
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data(repeating: 0, count: 509), eDf: Data(), encryptedKeyPacket: packet))
            packet[12] = 2
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: packet))
            packet[12] = 1; packet[14] ^= 1
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: packet))
        }
        do {
            let json = Data(#"{"vckInfo":"f00102","df":"e001","encKey":"000102030405060708090100010156308201520201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000420460ccd33f0a78d47e437141b2c43cfa952086cccf56940500121b6e570138726041033cc83335d5f84a1c733038e9dd1ff53"}"#.utf8)
            let material = try IngeekDownloadedKeyMaterial(clearDownloadJSON: json)
            XCTAssertEqual(material.authenticationPayload, data("e001f00102"))
            XCTAssertEqual(material.keyBytes, 32)
            XCTAssertEqual(try material.unwrap(using: wrapping, profile: .sha1MGF1SHA1), data("010e1b2835424f5c697683909daab7c4d1deebf805121f2c394653606d7a8794"))
            var packet = data("000102030405060708090100010156308201520201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000420460ccd33f0a78d47e437141b2c43cfa952086cccf56940500121b6e570138726041033cc83335d5f84a1c733038e9dd1ff53")
            var incompatible = packet
            incompatible[10] = material.keyBytes == 16 ? 1 : 0
            incompatible[11] = material.keyBytes == 16 ? 0 : 128
            let mismatch = try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: incompatible)
            XCTAssertThrowsError(try mismatch.unwrap(using: wrapping, profile: .sha1MGF1SHA1))
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data(repeating: 0, count: 509), eDf: Data(), encryptedKeyPacket: packet))
            packet[12] = 2
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: packet))
            packet[12] = 1; packet[14] ^= 1
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(vckInfo: Data([1]), eDf: Data(), encryptedKeyPacket: packet))
        }
        for value in ["0", "gg", "AA ", "0x00"] {
            let json = try JSONSerialization.data(withJSONObject: ["vckInfo": value, "df": "", "encKey": ""])
            XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(clearDownloadJSON: json))
        }
        XCTAssertThrowsError(try IngeekDownloadedKeyMaterial(clearDownloadJSON: Data(repeating: 0, count: 16385)))
    }
    func testFullSyntheticCandidateFlowWithoutRadio() throws {
        // Independent Python wire fixtures, native request->verify saved contexts, disposable RSA key.
        // Android transform and native zero-IV construction have separate validation; keys and vehicle replies here remain synthetic.
        let wrapping = try fixture()
        func response(serial: UInt16, id: UInt8, ciphertext: Data) throws -> Data {
            let prefix = Data([UInt8(serial >> 8), UInt8(serial & 255), id, 0, 90, 0])
            return try IngeekBLEFrame.wholeMessage(messageID: 0x90, unicode: 0xa1, serial: 900,
                                                   payload: prefix + ciphertext).encodeWholeMessage()
        }
        do {
            let material = try IngeekDownloadedKeyMaterial(clearDownloadJSON: Data(#"{"vckInfo":"f00102","df":"e001","encKey":"000102030405060708090080010146308201420201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000410460ccd33f0a78d47e437141b2c43cfa90410c7bddcfc5b52662e99c7124a36de83da"}"#.utf8))
            let rootKey = try material.unwrap(using: wrapping, profile: .sha1MGF1SHA1)
            let nonce = data("4041424344454647"), local = data("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f")
            let challengeWire = data("88dd9909bed787d1a5e6bc957420d17ac64a683f17f08e0c00f466c9a2c60b0b")
            let confirmationWire = data("88dd9909bed787d1a5e6bc957420d17a6b4fa172910a13536a0ceb5c5d6fbed50afac38361269084faa5b47d08e3d55a1ca72ab7906571e3f249c3e377fe11fb3934766cd3344f6710a7d1bbda415021")
            func makeBackend() throws -> IngeekClassicSessionBackend {
                var draws = 0
                return try IngeekClassicTAProfile.recoveredAndroidCBCNoPadding.makeBackend(rootKey: rootKey, entropy: { count in
                    draws += 1
                    guard (draws == 1 && count == 8) || (draws == 2 && count == 32) else { throw IngeekClassicSessionBackend.Failure.entropyFailure }
                    return count == 8 ? nonce : local
                })
            }
            let flow = try IngeekClassicHandshake(authenticationPayload: material.authenticationPayload, backend: makeBackend(), mtu: 185)
            let auth = try flow.start(now: 0)
            XCTAssertEqual(auth.first?.observedPayload, data("e001f00102"))
            let sessionRequest = try XCTUnwrap(flow.receive(response(serial: 1, id: 2, ciphertext: challengeWire), now: 1))
            XCTAssertEqual(sessionRequest.first?.observedPayload, data("88dd9909bed787d1a5e6bc957420d17a6b4fa172910a13536a0ceb5c5d6fbed5d57f3caec66f22fc93942bf5c948f9107f779087df5e8e8bcc0ad6f56873515324b2eb2ae245ae543c1523e035a189bf"))
            XCTAssertNil(flow.session)
            _ = try flow.receive(response(serial: 2, id: 3, ciphertext: confirmationWire), now: 2)
            XCTAssertEqual(flow.state, .sessionVerified)
            let session = try XCTUnwrap(flow.session)
            XCTAssertEqual(session.key, data("57c0f0385ac155784953a4bb49c16a0d"))
            XCTAssertEqual(session.initialCounterSeed, data("40414243444546471011121314151617"))
            let channel = try IngeekSessionCipher(key: session.key, transmitCounter: session.initialCounterSeed)
            XCTAssertEqual(try channel.seal(data("6f66666c696e652d73796e746865746963")), data("9bd64b33a481467323f99ba930dabe84bd0277572462094d4b3ea48b69feb997c7c3f716be27f76268fdfbb1f51cd3e0"))
            // New attempt, fresh deterministic entropy source, corrupted encrypted confirmation.
            let failed = try IngeekClassicHandshake(authenticationPayload: material.authenticationPayload, backend: makeBackend(), mtu: 185)
            _ = try failed.start(now: 0)
            _ = try failed.receive(response(serial: 1, id: 2, ciphertext: challengeWire), now: 1)
            var changed = confirmationWire; changed[0] ^= 1
            XCTAssertThrowsError(try failed.receive(response(serial: 2, id: 3, ciphertext: changed), now: 2))
            XCTAssertEqual(failed.state, .failed(.security)); XCTAssertNil(failed.session)
        }
        do {
            let material = try IngeekDownloadedKeyMaterial(clearDownloadJSON: Data(#"{"vckInfo":"f00102","df":"e001","encKey":"000102030405060708090100010156308201520201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000420460ccd33f0a78d47e437141b2c43cfa952086cccf56940500121b6e570138726041033cc83335d5f84a1c733038e9dd1ff53"}"#.utf8))
            let rootKey = try material.unwrap(using: wrapping, profile: .sha1MGF1SHA1)
            let nonce = data("4041424344454647"), local = data("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f")
            let challengeWire = data("dadcf84d4298748c1665a80814cf434146b579eaea4941c0f5d9a150a8866dd1")
            let confirmationWire = data("dadcf84d4298748c1665a80814cf434172e3e690f63bf16d39376e954466c86ae60d301712d81b5c40235add61675aa599400a4dd2bfab1210b1736ee51a981b2f0e441c2594d7d56141379b17251c8c")
            func makeBackend() throws -> IngeekClassicSessionBackend {
                var draws = 0
                return try IngeekClassicTAProfile.recoveredAndroidCBCNoPadding.makeBackend(rootKey: rootKey, entropy: { count in
                    draws += 1
                    guard (draws == 1 && count == 8) || (draws == 2 && count == 32) else { throw IngeekClassicSessionBackend.Failure.entropyFailure }
                    return count == 8 ? nonce : local
                })
            }
            let flow = try IngeekClassicHandshake(authenticationPayload: material.authenticationPayload, backend: makeBackend(), mtu: 185)
            let auth = try flow.start(now: 0)
            XCTAssertEqual(auth.first?.observedPayload, data("e001f00102"))
            let sessionRequest = try XCTUnwrap(flow.receive(response(serial: 1, id: 2, ciphertext: challengeWire), now: 1))
            XCTAssertEqual(sessionRequest.first?.observedPayload, data("dadcf84d4298748c1665a80814cf434172e3e690f63bf16d39376e954466c86a1dcb5b42fce9babaedf3715a1b9ceeb332081cb00111b3ac8f52a70a145088e0a306f1c25024209bf9b39539c7b91ca3"))
            XCTAssertNil(flow.session)
            _ = try flow.receive(response(serial: 2, id: 3, ciphertext: confirmationWire), now: 2)
            XCTAssertEqual(flow.state, .sessionVerified)
            let session = try XCTUnwrap(flow.session)
            XCTAssertEqual(session.key, data("7d577c2a006026536efe9516eeb65e3557c0f0385ac155784953a4bb49c16a0d"))
            XCTAssertEqual(session.initialCounterSeed, data("40414243444546471011121314151617"))
            let channel = try IngeekSessionCipher(key: session.key, transmitCounter: session.initialCounterSeed)
            XCTAssertEqual(try channel.seal(data("6f66666c696e652d73796e746865746963")), data("760e4107a3c42f93e91562932400b5f2efed956667ca525e83f225ff198835588dc4a457ce791d6c84323749cfd56b51"))
            // New attempt, fresh deterministic entropy source, corrupted encrypted confirmation.
            let failed = try IngeekClassicHandshake(authenticationPayload: material.authenticationPayload, backend: makeBackend(), mtu: 185)
            _ = try failed.start(now: 0)
            _ = try failed.receive(response(serial: 1, id: 2, ciphertext: challengeWire), now: 1)
            var changed = confirmationWire; changed[0] ^= 1
            XCTAssertThrowsError(try failed.receive(response(serial: 2, id: 3, ciphertext: changed), now: 2))
            XCTAssertEqual(failed.state, .failed(.security)); XCTAssertNil(failed.session)
        }
    }
    func testWrongWrappingKeyRejectsEnvelope() throws {
        let other = try IngeekRSAWrappingKey.generateEphemeral()
        let envelope = try IngeekWrappedKeyEnvelope(der: data("308201420201000482010097843f74193490d704135d361992adb8bd6436c31b3c9f9bbcb7e75831c6758b0e03d7a3aa968907d5d6ecfe9df5da6793aed8377ff88cf6827abee30f5f1d8bf991e5163ebbda58dc86c69c51ea78ff773b355992bbab2bf9a13febb2889dce0c42965ea46d374184bfa8312e2b7cc7e52037063439750c5c2219c8e23cb6a5db75081875e8351060a5d742308badbf4818052c638cf11ff223b82676c7f15f7ca6bf19c214275728a217098cd3f8582065a336e31c0c0032297e86a71548f0b644844442f23fb4c17f58f0b12705ae90c6944980eb550089395ce30937e37171fcbcb4fe1116714431ab7984b5517122d15be0019ff53d2da7fbc6af4a4971040c000102030405060708090a0b3007020103300205000410460ccd33f0a78d47e437141b2c43cfa90410c7bddcfc5b52662e99c7124a36de83da"))
        XCTAssertThrowsError(try other.unwrap(envelope, profile: .sha1MGF1SHA1))
    }
}
