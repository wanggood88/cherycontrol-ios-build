import XCTest
@testable import CheryBLEKeySDK

final class IngeekBLEFragmentationTests: XCTestCase {
    private func packet(_ marker: UInt8, serial: UInt16 = 0x1234, messageID: UInt8 = 0x90,
                        declared: UInt16 = 0xFFFF, answerSerial: UInt16 = 0xABCD,
                        answerID: UInt8 = 3, stage: UInt8 = 4,
                        content: [UInt8] = []) -> Data {
        let body = Data([UInt8(answerSerial >> 8), UInt8(answerSerial & 255), answerID, stage, 5, 6] + content)
        return IngeekBLEFrame(messageID: messageID, unicode: marker, declaredBodyLength: declared,
                              serial: serial, observedPayload: body).encodeObservedPacket()
    }
    private func assertError<T>(_ expected: IngeekBLEFragmentError,
                                _ block: () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try block(), file: file, line: line) {
            XCTAssertEqual($0 as? IngeekBLEFragmentError, expected, file: file, line: line)
        }
    }

    func testRequestBoundaryAndBigEndianHeader() throws {
        // MTU23 ->14 request-body bytes; outer6 leaves the ATT3-byte overhead.
        let short = try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 7, count: 14),
                                                           messageID: 3, serial: 0xFEDC, mtu: 23)
        XCTAssertEqual(short.count, 1)
        XCTAssertEqual(short[0].unicode, 0xA1)
        XCTAssertEqual(Array(short[0].encodeObservedPacket().prefix(6)), [3, 0xA1, 0, 14, 0xFE, 0xDC])
        let body = Data(0..<29)
        let parts = try IngeekBLERequestFragmenter.fragment(body: body, messageID: 3, serial: 0xFEDC, mtu: 23)
        XCTAssertEqual(parts.map(\.unicode), [0xF3, 2, 1])
        XCTAssertEqual(parts.map(\.declaredBodyLength), [29, 14, 1])
        XCTAssertEqual(parts.map(\.serial), [0xFEDC, 0xFEDC, 0xFEDC])
        XCTAssertTrue(parts.allSatisfy { $0.encodeObservedPacket().count <= 20 })
        XCTAssertEqual(parts.reduce(into: Data()) { $0.append($1.observedPayload) }, body)
    }
    func testRequestExactMultipleEmptyAndSlice() throws {
        let parts = try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 1, count: 28), messageID: 1, serial: 0, mtu: 23)
        XCTAssertEqual(parts.map(\.unicode), [0xF2, 1])
        XCTAssertEqual(parts.map { $0.observedPayload.count }, [14, 14])
        let empty = try IngeekBLERequestFragmenter.fragment(body: Data(), messageID: 1, serial: 0, mtu: 23)
        XCTAssertEqual(empty.count, 1)
        XCTAssertEqual(empty[0].declaredBodyLength, 0)
        let slice = Data([99, 10, 11, 12]).dropFirst()
        let sliced = try IngeekBLERequestFragmenter.fragment(body: slice, messageID: 1, serial: 0, mtu: 10)
        XCTAssertEqual(sliced.map(\.observedPayload), [Data([10]), Data([11]), Data([12])])
    }
    func testRequestLimitsRejectMarkerAndSignedShortOverflow() throws {
        for mtu in [Int.min, -1, 0, 9] {
            assertError(.invalidMTU(mtu)) { try IngeekBLERequestFragmenter.fragment(body: Data(), messageID: 0, serial: 0, mtu: mtu) }
        }
        let fifteen = try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 0, count: 15), messageID: 1, serial: 1, mtu: 10)
        XCTAssertEqual(fifteen[0].unicode, 0xFF)
        XCTAssertEqual(fifteen.last?.unicode, 1)
        assertError(.tooManyFragments(16)) { try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 0, count: 16), messageID: 0, serial: 0, mtu: 10) }
        assertError(.bodyTooLarge(32768)) { try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 0, count: 32768), messageID: 0, serial: 0, mtu: Int.max) }
        let maximum = try IngeekBLERequestFragmenter.fragment(body: Data(repeating: 0, count: 32767), messageID: 0, serial: 0xFFFF, mtu: Int.max)
        XCTAssertEqual(maximum[0].declaredBodyLength, 32767)
    }
    func testSingleResponsePrefixFieldsAndLengthValidation() throws {
        var assembler = IngeekBLEResponseAssembler()
        let response = try XCTUnwrap(assembler.observe(packet(0xA1, declared: 8, content: [10, 11])))
        XCTAssertEqual(response.outerSerial, 0x1234)
        XCTAssertEqual(response.prefix.answerSerial, 0xABCD)
        XCTAssertEqual(response.prefix.answerID, 3)
        XCTAssertEqual(response.prefix.stage, 4)
        XCTAssertEqual(response.prefix.result, 5)
        XCTAssertEqual(response.prefix.errorCode, 6)
        XCTAssertEqual(response.content, Data([10, 11]))
        XCTAssertEqual(response.normalizedBody, Data([0xAB, 0xCD, 3, 4, 5, 6, 10, 11]))
        XCTAssertEqual(assembler.activeStreamCount, 0)
        XCTAssertThrowsError(try assembler.observe(packet(0xA1, declared: 9, content: [10, 11]))) {
            XCTAssertEqual($0 as? IngeekBLEFrame.FrameError, .bodyLengthMismatch(declared: 9, actual: 8))
        }
    }
    func testDirectionSpecificResponseAssemblyPreservesFirstPrefixAndUntrustedTotal() throws {
        var assembler = IngeekBLEResponseAssembler()
        XCTAssertNil(try assembler.observe(packet(0xF3, declared: 65535, content: [10])))
        XCTAssertNil(try assembler.observe(packet(2, declared: 777, stage: 9, content: [11, 12])))
        let value = try XCTUnwrap(assembler.observe(packet(1, declared: 0, stage: 10, content: [13])))
        XCTAssertEqual(value.declaredTotal, 65535) // Must not reserve/compare this untrusted claim.
        XCTAssertEqual(value.firstUnicode, 0xF3)
        XCTAssertEqual(value.fragmentCount, 3)
        XCTAssertEqual(value.content, Data([10, 11, 12, 13]))
        XCTAssertEqual(value.prefixes.map(\.stage), [4, 9, 10])
        XCTAssertEqual(value.normalizedBody, Data([0xAB, 0xCD, 3, 4, 5, 6, 10, 11, 12, 13]))
        XCTAssertEqual(assembler.bufferedByteCount, 0)
    }
    func testTwoStreamsStayIsolatedByOuterSerialAndExposeAnswerSerial() throws {
        var assembler = IngeekBLEResponseAssembler()
        XCTAssertNil(try assembler.observe(packet(0xF2, serial: 1, answerSerial: 100, content: [1])))
        XCTAssertNil(try assembler.observe(packet(0xF2, serial: 2, answerSerial: 200, content: [2])))
        XCTAssertEqual(assembler.activeStreamCount, 2)
        let second = try XCTUnwrap(assembler.observe(packet(1, serial: 2, answerSerial: 200, content: [3])))
        XCTAssertEqual(second.outerSerial, 2)
        XCTAssertEqual(second.prefix.answerSerial, 200)
        XCTAssertEqual(second.content, Data([2, 3]))
        XCTAssertEqual(assembler.activeStreamCount, 1)
        let first = try XCTUnwrap(assembler.observe(packet(1, serial: 1, answerSerial: 100, content: [4])))
        XCTAssertEqual(first.content, Data([1, 4]))
        XCTAssertEqual(assembler.activeStreamCount, 0)
    }
    func testMissingFirstUnknownAndReorderedFragmentsFailWithoutMutation() throws {
        var assembler = IngeekBLEResponseAssembler()
        assertError(.orphanContinuation(serial: 0x1234, marker: 1)) { try assembler.observe(packet(1)) }
        for marker: UInt8 in [0, 0xF0, 0xF1, 0x37, 0xA0] {
            assertError(.unknownStartMarker(marker)) { try assembler.observe(packet(marker)) }
        }
        XCTAssertNil(try assembler.observe(packet(0xF3, content: [1])))
        let bytes = assembler.bufferedByteCount
        assertError(.countdown(expected: 2, actual: 1)) { try assembler.observe(packet(1, content: [99])) }
        XCTAssertEqual(assembler.bufferedByteCount, bytes)
        XCTAssertNil(try assembler.observe(packet(2, content: [2])))
        assertError(.countdown(expected: 1, actual: 2)) { try assembler.observe(packet(2, content: [99])) }
        let final = try XCTUnwrap(assembler.observe(packet(1, content: [3])))
        XCTAssertEqual(final.content, Data([1, 2, 3]))
    }
    func testCrossStreamIdentityAndDuplicateStartRejected() throws {
        var assembler = IngeekBLEResponseAssembler()
        XCTAssertNil(try assembler.observe(packet(0xF2, content: [1])))
        assertError(.streamAlreadyExists(0x1234)) { try assembler.observe(packet(0xF2)) }
        assertError(.streamAlreadyExists(0x1234)) { try assembler.observe(packet(0xA1, declared: 6)) }
        assertError(.streamIdentityChanged(0x1234)) { try assembler.observe(packet(1, messageID: 0x91)) }
        assertError(.streamIdentityChanged(0x1234)) { try assembler.observe(packet(1, answerSerial: 7)) }
        assertError(.streamIdentityChanged(0x1234)) { try assembler.observe(packet(1, answerID: 7)) }
        assertError(.orphanContinuation(serial: 7, marker: 1)) { try assembler.observe(packet(1, serial: 7)) }
        let final = try XCTUnwrap(assembler.observe(packet(1, content: [2])))
        XCTAssertEqual(final.content, Data([1, 2]))
    }
    func testBufferStreamPacketAndFragmentLimits() throws {
        let limits = try IngeekBLEResponseAssembler.Limits(maxStreams: 1, maxBufferedBytes: 26, maxFragments: 2, maxPacketBytes: 20)
        var assembler = IngeekBLEResponseAssembler(limits: limits)
        assertError(.fragmentLimit) { try assembler.observe(packet(0xF3)) }
        XCTAssertNil(try assembler.observe(packet(0xF2, serial: 1, content: [1]))) //13 bytes
        assertError(.streamLimit) { try assembler.observe(packet(0xF2, serial: 2)) }
        assertError(.byteLimit) { try assembler.observe(packet(1, serial: 1, content: [2, 3])) } //15 more
        XCTAssertEqual(assembler.bufferedByteCount, 13)
        XCTAssertNotNil(try assembler.observe(packet(1, serial: 1, content: [2]))) //13 more exactly
        assertError(.packetTooLarge(21)) { try assembler.observe(packet(0xA1, declared: 15, content: Array(repeating: 1, count: 9))) }
        let tiny = try IngeekBLEResponseAssembler.Limits(maxBufferedBytes: 12)
        var tinyAssembler = IngeekBLEResponseAssembler(limits: tiny)
        assertError(.byteLimit) { try tinyAssembler.observe(packet(0xA1, declared: 7, content: [1])) }
        XCTAssertEqual(tinyAssembler.bufferedByteCount, 0)
    }
    func testMalformedPrefixAndExplicitCleanup() throws {
        var assembler = IngeekBLEResponseAssembler()
        XCTAssertThrowsError(try assembler.observe(Data([1, 2])))
        let small = IngeekBLEFrame(messageID: 1, unicode: 0xA1, declaredBodyLength: 5, serial: 0, observedPayload: Data(repeating: 0, count: 5))
        assertError(.responsePrefixTooShort(5)) { try assembler.observe(small.encodeObservedPacket()) }
        XCTAssertNil(try assembler.observe(packet(0xF2, serial: 1)))
        XCTAssertNil(try assembler.observe(packet(0xF2, serial: 2)))
        assembler.discard(serial: 1)
        XCTAssertEqual(assembler.activeStreamCount, 1)
        assembler.reset()
        XCTAssertEqual(assembler.activeStreamCount, 0)
        XCTAssertEqual(assembler.bufferedByteCount, 0)
    }
    func testInvalidLimitsAreRejected() {
        assertError(.invalidLimits) { try IngeekBLEResponseAssembler.Limits(maxStreams: 0) }
        assertError(.invalidLimits) { try IngeekBLEResponseAssembler.Limits(maxBufferedBytes: 0) }
        assertError(.invalidLimits) { try IngeekBLEResponseAssembler.Limits(maxFragments: 16) }
        assertError(.invalidLimits) { try IngeekBLEResponseAssembler.Limits(maxPacketBytes: 11) }
    }
}
