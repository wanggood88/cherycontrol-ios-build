import XCTest
@testable import CheryBLEKeySDK

final class IngeekClassicHandshakeTests: XCTestCase {
    enum TestError: Error { case unexpectedTAInput }
    private func data(_ text: String) -> Data {
        let bytes = Array(text.utf8)
        return Data(stride(from: 0, to: bytes.count, by: 2).map { UInt8(String(bytes: bytes[$0...$0+1], encoding: .utf8)!, radix: 16)! })
    }
    struct Vector { let challenge: Data; let nonce: Data; let local: Data; let reply: Data; let key: Data; let seed: Data }
    private func vector(_ width: Int = 16) -> Vector {
        switch width {
        case 16: return Vector(challenge: data("101112131415161718191a1b1c1d1e1f2021222324252627"), nonce: data("4041424344454647"), local: data("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f"), reply: data("101112131415161718191a1b1c1d1e1f20212223242526274041424344454647909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf80000000000000000000000000000000"), key: data("57c0f0385ac155784953a4bb49c16a0d"), seed: data("40414243444546471011121314151617"))
        case 32: return Vector(challenge: data("101112131415161718191a1b1c1d1e1f2021222324252627"), nonce: data("4041424344454647"), local: data("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f"), reply: data("101112131415161718191a1b1c1d1e1f20212223242526274041424344454647909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf80000000000000000000000000000000"), key: data("7d577c2a006026536efe9516eeb65e3557c0f0385ac155784953a4bb49c16a0d"), seed: data("40414243444546471011121314151617"))
        default: fatalError("test fixture width")
        }
    }
    private let challengeWire = Data(repeating: 0x11, count: 32)
    private let requestWire = Data(repeating: 0x22, count: 80)
    private let confirmationWire = Data(repeating: 0x33, count: 80)

    final class Spy: IngeekClassicHandshakeBackend {
        let real: IngeekClassicHandshakeBackend
        var begins = 0, finishes = 0
        init(_ real: IngeekClassicHandshakeBackend) { self.real = real }
        func makeSessionRequest(encryptedChallenge: Data) throws -> Data { begins += 1; return try real.makeSessionRequest(encryptedChallenge: encryptedChallenge) }
        func verifySessionReply(_ encryptedReply: Data) throws -> IngeekSessionDerivation.Material { finishes += 1; return try real.verifySessionReply(encryptedReply) }
        func reset() { real.reset() }
    }
    private func backend(_ width: Int = 16, badNonce: Bool = false) throws -> Spy {
        let v = vector(width), challengeWire = self.challengeWire, requestWire = self.requestWire, confirmationWire = self.confirmationWire
        var draws = 0
        let backend = try IngeekClassicSessionBackend(keyBytes: width, encrypt: { plain in
            let expected = v.challenge + v.nonce + v.local + Data([0x80]) + Data(repeating: 0, count: 15)
            guard plain == expected else { throw TestError.unexpectedTAInput }
            return requestWire
        }, decrypt: { wire in
            if wire == challengeWire { return v.challenge }
            if wire == confirmationWire {
                var reply = v.reply
                if badNonce { reply[0] ^= 1 }
                return reply
            }
            throw TestError.unexpectedTAInput
        }, entropy: { size in
            draws += 1
            guard (draws == 1 && size == 8) || (draws == 2 && size == 32) else { throw TestError.unexpectedTAInput }
            return size == 8 ? v.nonce : v.local
        })
        return Spy(backend)
    }
    private func response(serial: UInt16, id: UInt8, content: Data, result: UInt8 = 0,
                          stage: UInt8 = 0, error: UInt8 = 0, outerID: UInt8 = 0x90) throws -> Data {
        let prefix = Data([UInt8(serial >> 8), UInt8(serial & 255), id, stage, result, error])
        return try IngeekBLEFrame.wholeMessage(messageID: outerID, unicode: 0xa1, serial: 600,
                                               payload: prefix + content).encodeWholeMessage()
    }
    private func pieces(serial: UInt16, id: UInt8, content: Data) -> [Data] {
        let prefix = Data([UInt8(serial >> 8), UInt8(serial & 255), id, 1, 90, 0])
        let split = content.count / 2
        return [IngeekBLEFrame(messageID: 0x90, unicode: 0xf2, declaredBodyLength: UInt16(content.count + 6), serial: 600, observedPayload: prefix + content.prefix(split)).encodeObservedPacket(),
                IngeekBLEFrame(messageID: 0x90, unicode: 1, declaredBodyLength: UInt16(content.count - split + 6), serial: 600, observedPayload: prefix + content.dropFirst(split)).encodeObservedPacket()]
    }

    func testNativeStatePassedBetweenRequestAndVerification() throws {
        // Native requestSession saved contexts are passed into actual native verifySession replays.
        // TA encryption/decryption is modeled here; expected session key/seed come from those replays.
        for width in [16, 32] {
            let spy = try backend(width)
            let handshake = try IngeekClassicHandshake(authenticationPayload: Data([1, 2, 3]), backend: spy, mtu: 23, firstSerial: 32767)
            let auth = try handshake.start(now: 0)
            XCTAssertEqual(auth.first?.messageID, 2)
            XCTAssertEqual(handshake.state, .awaitingChallenge(32767))
            XCTAssertNil(handshake.session)
            let authPieces = pieces(serial: 32767, id: 2, content: challengeWire)
            XCTAssertNil(try handshake.receive(authPieces[0], now: 1))
            XCTAssertEqual(spy.begins, 0)
            let session = try XCTUnwrap(handshake.receive(authPieces[1], now: 2))
            XCTAssertTrue(session.count > 1)
            XCTAssertTrue(session.allSatisfy { $0.messageID == 3 && $0.serial == 1 })
            XCTAssertEqual(handshake.state, .awaitingConfirmation(1))
            XCTAssertNil(handshake.session) // Sending/writing all fragments never establishes auth.
            let replyPieces = pieces(serial: 1, id: 3, content: confirmationWire)
            XCTAssertNil(try handshake.receive(replyPieces[0], now: 3))
            XCTAssertNil(handshake.session)
            XCTAssertNil(try handshake.receive(replyPieces[1], now: 4))
            XCTAssertEqual(handshake.state, .sessionVerified)
            XCTAssertEqual(handshake.session?.key, vector(width).key)
            XCTAssertEqual(handshake.session?.initialCounterSeed, vector(width).seed)
            XCTAssertEqual(spy.begins, 1); XCTAssertEqual(spy.finishes, 1)
            XCTAssertNil(try handshake.receive(replyPieces[1], now: 4.5))
            XCTAssertEqual(spy.finishes, 1) // Duplicate complete response is not consumed twice.
            handshake.cancel()
            XCTAssertNil(handshake.session)
        }
    }
    func testForeignSerialDoesNotAdvanceOrExtendTimeout() throws {
        let spy = try backend()
        let h = try IngeekClassicHandshake(authenticationPayload: Data([1]), backend: spy, mtu: 185)
        _ = try h.start(now: 0)
        XCTAssertNil(try h.receive(response(serial: 55, id: 2, content: challengeWire), now: 4))
        XCTAssertEqual(spy.begins, 0)
        XCTAssertTrue(try h.checkTimeout(now: 5))
        XCTAssertEqual(h.state, .failed(.timeout))
        XCTAssertNil(h.session)
    }
    func testNonzeroWireResultNeverOverridesCryptographicFailure() throws {
        let spy = try backend(badNonce: true)
        let h = try IngeekClassicHandshake(authenticationPayload: Data([1]), backend: spy, mtu: 185)
        _ = try h.start(now: 0)
        _ = try h.receive(response(serial: 1, id: 2, content: challengeWire, result: 90, stage: 6), now: 1)
        XCTAssertEqual(h.state, .awaitingConfirmation(2))
        XCTAssertThrowsError(try h.receive(response(serial: 2, id: 3, content: confirmationWire, result: 0), now: 2))
        XCTAssertEqual(h.state, .failed(.security)); XCTAssertNil(h.session)
    }
    func testPeerErrorStopsBeforeTAAndCancelClearsPending() throws {
        let spy = try backend()
        let h = try IngeekClassicHandshake(authenticationPayload: Data([1]), backend: spy, mtu: 185)
        _ = try h.start(now: 0)
        XCTAssertThrowsError(try h.receive(response(serial: 1, id: 2, content: challengeWire, error: 9), now: 1))
        XCTAssertEqual(h.state, .failed(.peerError(9))); XCTAssertEqual(spy.begins, 0)
        XCTAssertThrowsError(try h.start(now: 2))
        h.reset(); _ = try h.start(now: 3); h.cancel()
        XCTAssertEqual(h.state, .cancelled); XCTAssertNil(h.session)
        XCTAssertNil(try h.receive(response(serial: 2, id: 2, content: challengeWire), now: 4))
    }
    func testStrictEchoIsOptInLocalPolicy() throws {
        for strict in [false, true] {
            let h = try IngeekClassicHandshake(authenticationPayload: Data([1]), backend: backend(), mtu: 185,
                replyPolicy: strict ? .strictEcho : .sdkSerialOnly)
            _ = try h.start(now: 0)
            let packet = try response(serial: 1, id: 0, content: challengeWire, outerID: 0x99)
            if strict { XCTAssertThrowsError(try h.receive(packet, now: 1)); XCTAssertEqual(h.state, .failed(.replyIdentity)) }
            else { XCTAssertNotNil(try h.receive(packet, now: 1)); XCTAssertEqual(h.state, .awaitingConfirmation(2)) }
        }
    }
    func testDeadlineMalformedInputAndClockRegressionFailClosed() throws {
        for mode in 0..<3 {
            let h = try IngeekClassicHandshake(authenticationPayload: Data([1]), backend: backend(), mtu: 185)
            _ = try h.start(now: 10)
            if mode == 0 { XCTAssertThrowsError(try h.receive(response(serial: 1, id: 2, content: challengeWire), now: 15)); XCTAssertEqual(h.state, .failed(.timeout)) }
            if mode == 1 { XCTAssertThrowsError(try h.receive(Data([1, 2]), now: 11)); XCTAssertEqual(h.state, .failed(.invalidFrame)) }
            if mode == 2 { XCTAssertThrowsError(try h.checkTimeout(now: 9)); XCTAssertEqual(h.state, .failed(.invalidClock)) }
            XCTAssertNil(h.session)
        }
    }
    func testBackendCannotReuseOrKeepFailedExchange() throws {
        let b = try backend()
        _ = try b.makeSessionRequest(encryptedChallenge: challengeWire)
        XCTAssertThrowsError(try b.makeSessionRequest(encryptedChallenge: challengeWire))
        XCTAssertThrowsError(try b.verifySessionReply(Data()))
        XCTAssertThrowsError(try b.verifySessionReply(confirmationWire))
    }
}
