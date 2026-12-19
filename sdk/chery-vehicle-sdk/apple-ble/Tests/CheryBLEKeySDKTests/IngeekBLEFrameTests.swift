import XCTest
@testable import CheryBLEKeySDK

final class IngeekBLEFrameTests: XCTestCase {
    func testBigEndianFieldsAndExactOfflineRoundTrip() throws {
        let raw = Data([0x90, 0xA1, 0, 3, 0x12, 0x34, 0xAA, 0xBB, 0xCC])
        let frame = try IngeekBLEFrame.decodeWholeMessage(raw)
        XCTAssertEqual(frame.messageID, 0x90)
        XCTAssertEqual(frame.unicode, 0xA1)
        XCTAssertEqual(frame.declaredBodyLength, 3)
        XCTAssertEqual(frame.serial, 0x1234)
        XCTAssertEqual(frame.observedPayload, Data([0xAA, 0xBB, 0xCC]))
        XCTAssertEqual(try frame.encodeWholeMessage(), raw)
    }

    func testEveryTruncatedHeaderIsRejected() {
        for count in 0..<6 {
            XCTAssertThrowsError(try IngeekBLEFrame.decodeObservedPacket(Data(repeating: 0, count: count))) {
                XCTAssertEqual($0 as? IngeekBLEFrame.FrameError, .truncatedHeader(actual: count))
            }
        }
    }

    func testFragmentPayloadIsPreservedWithoutInventingReassemblyRules() throws {
        for marker: UInt8 in [0xA1, 0xF0, 0x01, 0x37, 0xFF] {
            let raw = Data([0x11, marker, 0x01, 0x23, 0xFE, 0xDC, 0x42])
            let frame = try IngeekBLEFrame.decodeObservedPacket(raw)
            XCTAssertEqual(frame.unicode, marker)
            XCTAssertEqual(frame.declaredBodyLength, 0x0123)
            XCTAssertEqual(frame.serial, 0xFEDC)
            XCTAssertEqual(frame.encodeObservedPacket(), raw)
            XCTAssertThrowsError(try frame.validateWholeMessageLength()) {
                XCTAssertEqual($0 as? IngeekBLEFrame.FrameError, .bodyLengthMismatch(declared: 291, actual: 1))
            }
            XCTAssertThrowsError(try IngeekBLEFrame.decodeWholeMessage(raw))
        }
    }

    func testExcessPayloadIsVisibleAndCannotPassWholeValidation() throws {
        let raw = Data([0, 0, 0, 1, 0, 0, 0xAA, 0xBB])
        let observed = try IngeekBLEFrame.decodeObservedPacket(raw)
        XCTAssertEqual(observed.observedPayload.count, 2)
        XCTAssertEqual(observed.encodeObservedPacket(), raw)
        XCTAssertThrowsError(try observed.encodeWholeMessage()) {
            XCTAssertEqual($0 as? IngeekBLEFrame.FrameError, .bodyLengthMismatch(declared: 1, actual: 2))
        }
    }

    func testSerialBoundariesAreUnsignedAndNeverAutoIncremented() throws {
        for serial: UInt16 in [0, 0x7FFF, 0x8000, 0xFFFF] {
            let frame = try IngeekBLEFrame.wholeMessage(messageID: 1, unicode: 0xA1, serial: serial, payload: Data())
            let raw = try frame.encodeWholeMessage()
            XCTAssertEqual(Array(raw.suffix(2)), [UInt8(serial >> 8), UInt8(serial & 255)])
            XCTAssertEqual(try IngeekBLEFrame.decodeWholeMessage(raw), frame)
        }
    }

    func testMaximumBodyLengthAndOverflow() throws {
        let payload = Data(repeating: 0xAB, count: 65535)
        let frame = try IngeekBLEFrame.wholeMessage(messageID: 2, unicode: 0x37, serial: 0xFFFF, payload: payload)
        let encoded = try frame.encodeWholeMessage()
        XCTAssertEqual(Array(encoded.prefix(6)), [2, 0x37, 0xFF, 0xFF, 0xFF, 0xFF])
        XCTAssertEqual(try IngeekBLEFrame.decodeWholeMessage(encoded), frame)
        XCTAssertThrowsError(try IngeekBLEFrame.wholeMessage(messageID: 0, unicode: 0, serial: 0,
                                                           payload: Data(repeating: 0, count: 65536))) {
            XCTAssertEqual($0 as? IngeekBLEFrame.FrameError, .bodyTooLarge(actual: 65536))
        }
    }

    func testNonZeroBasedDataSliceDecodesWithoutIndexAssumptions() throws {
        let storage = Data([0xEE, 0xEE, 0x90, 0xF0, 0, 1, 0x80, 0, 0xAA])
        let slice = storage.dropFirst(2)
        XCTAssertNotEqual(slice.startIndex, 0)
        let frame = try IngeekBLEFrame.decodeWholeMessage(slice)
        XCTAssertEqual(frame.serial, 0x8000)
        XCTAssertEqual(frame.observedPayload, Data([0xAA]))
        XCTAssertEqual(frame.encodeObservedPacket(), Data(slice))
    }
}
