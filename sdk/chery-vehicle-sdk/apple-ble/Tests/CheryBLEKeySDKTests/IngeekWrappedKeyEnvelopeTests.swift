import XCTest
@testable import CheryBLEKeySDK
final class IngeekWrappedKeyEnvelopeTests: XCTestCase {
    private func data(_ text: String) -> Data {
        let bytes = Array(text.utf8)
        return Data(stride(from: 0, to: bytes.count, by: 2).map { UInt8(String(bytes: bytes[$0...$0+1], encoding: .utf8)!, radix: 16)! })
    }
    func testIndependentAESGCMVectors() throws {
        do {
            let der = data("3082014202010004820100000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff040c000102030405060708090a0b30070201033002050004104e16c931f0a5894dec2de0093c71dbc3041057597b0588c23d2f4c665b46832b1b77")
            let envelope = try IngeekWrappedKeyEnvelope(der: der)
            XCTAssertEqual(envelope.nonce, data("000102030405060708090a0b"))
            XCTAssertEqual(envelope.keyDescriptionDER, data("300702010330020500"))
            XCTAssertEqual(try envelope.unwrap(transportKey: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")), data("09141f2a35404b56616c77828d98a3ae"))
        }
        do {
            let der = data("3082014a02010004820100000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff040c000102030405060708090a0b30070201033002050004184e16c931f0a5894dec2de0093c71dbc33a1248ee158ba47a0410c49bf9e02b4eb564bdba075817c4b775")
            let envelope = try IngeekWrappedKeyEnvelope(der: der)
            XCTAssertEqual(envelope.nonce, data("000102030405060708090a0b"))
            XCTAssertEqual(envelope.keyDescriptionDER, data("300702010330020500"))
            XCTAssertEqual(try envelope.unwrap(transportKey: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")), data("09141f2a35404b56616c77828d98a3aeb9c4cfdae5f0fb06"))
        }
        do {
            let der = data("3082015202010004820100000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff040c000102030405060708090a0b30070201033002050004204e16c931f0a5894dec2de0093c71dbc33a1248ee158ba47a297bc2b7202153ec041024212ab0f2e7d7971594edc2cfaa0a72")
            let envelope = try IngeekWrappedKeyEnvelope(der: der)
            XCTAssertEqual(envelope.nonce, data("000102030405060708090a0b"))
            XCTAssertEqual(envelope.keyDescriptionDER, data("300702010330020500"))
            XCTAssertEqual(try envelope.unwrap(transportKey: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")), data("09141f2a35404b56616c77828d98a3aeb9c4cfdae5f0fb06111c27323d48535e"))
        }
    }
    func testTamperingAndWrongTransportKeyAreRejected() throws {
        let original = data("3082014202010004820100000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff040c000102030405060708090a0b30070201033002050004104e16c931f0a5894dec2de0093c71dbc3041057597b0588c23d2f4c665b46832b1b77")
        let key = data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
        let description = data("300702010330020500")
        var tagChanged = original; tagChanged[tagChanged.count - 1] ^= 1
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: tagChanged).unwrap(transportKey: key))
        var aadChanged = original
        let range = try XCTUnwrap(aadChanged.range(of: description))
        aadChanged[range.upperBound - 2] = 4 // Different opaque authorization bytes, same DER length.
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: aadChanged).unwrap(transportKey: key))
        let envelope = try IngeekWrappedKeyEnvelope(der: original)
        XCTAssertThrowsError(try envelope.unwrap(transportKey: Data(repeating: 0xff, count: 32)))
        XCTAssertThrowsError(try envelope.unwrap(transportKey: Data(repeating: 0, count: 16)))
    }
    func testMalformedDERAndResourceBounds() throws {
        let der = data("3082014202010004820100000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff040c000102030405060708090a0b30070201033002050004104e16c931f0a5894dec2de0093c71dbc3041057597b0588c23d2f4c665b46832b1b77")
        for size in 0..<der.count { XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: der.prefix(size))) }
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: der + Data([0])))
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: Data(repeating: 0, count: 4097)))
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: Data([0x30, 0x80, 0, 0])))
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: Data([0x30, 0x82, 0, 1, 0])))
        var version = der
        let marker = try XCTUnwrap(version.range(of: Data([2, 1, 0])))
        version[marker.upperBound - 1] = 1
        XCTAssertThrowsError(try IngeekWrappedKeyEnvelope(der: version))
    }
}
