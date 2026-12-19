import XCTest
@testable import CheryBLEKeySDK
final class IngeekInformationQueryTests: XCTestCase {
    private func hello() -> Data {
        var data = Data(repeating: 0, count: 30)
        data[2] = 1; data[4] = 2; data[11] = 1; data[23] = 0x21
        return data
    }
    private func response(serial: UInt16, outer: UInt8 = 0x90, error: UInt8 = 0) throws -> Data {
        try IngeekBLEFrame.wholeMessage(messageID: outer, unicode: 0xa1, serial: 900,
            payload: Data([UInt8(serial >> 8), UInt8(serial & 255), 0xff, 0, 90, error, 1, 17]) + hello()).encodeWholeMessage()
    }
    func testKnownRequestBytesStayWithinShortWriteLimit() throws {
        for limit in [8, 19, 20, 182, 512] {
            let query = try IngeekInformationQuery(serial: 7, maximumWriteLength: limit)
            let frames = try query.requestPackets.map(IngeekBLEFrame.decodeObservedPacket)
            XCTAssertTrue(query.requestPackets.allSatisfy { $0.count <= min(limit, 20) })
            XCTAssertTrue(frames.allSatisfy { $0.messageID == 0xff && $0.serial == 7 })
            XCTAssertEqual(frames.reduce(into: Data()) { $0.append($1.observedPayload) },
                           Data([1, 17, 0, 0, 15, 255, 0, 0, 0, 7, 1, 0, 1, 0, 0, 2, 0, 0, 0]))
            XCTAssertFalse(query.completed)
        }
        let query = try IngeekInformationQuery(serial: 7, maximumWriteLength: 512)
        let frames = try query.requestPackets.map(IngeekBLEFrame.decodeObservedPacket)
        XCTAssertEqual(frames.map(\.unicode), [0xf2, 1])
        XCTAssertEqual(frames.map(\.declaredBodyLength), [19, 5])
    }
    func testMatchedInformationAndForeignPackets() throws {
        var query = try IngeekInformationQuery(serial: 7, maximumWriteLength: 20)
        XCTAssertNil(try query.observe(response(serial: 8)))
        XCTAssertNil(try query.observe(response(serial: 7, outer: 0x91)))
        XCTAssertFalse(query.completed)
        let info = try XCTUnwrap(query.observe(response(serial: 7)))
        XCTAssertEqual(info.advertisingType, 1); XCTAssertEqual(info.locationType, 2)
        XCTAssertTrue(query.completed)
        XCTAssertNil(try query.observe(response(serial: 7)))
    }
    func testFragmentedInformationUsesNormalizedOffsets() throws {
        var query = try IngeekInformationQuery(serial: 7, maximumWriteLength: 20)
        let content = Data([1, 17]) + hello()
        let prefix = Data([0, 7, 0xff, 0, 90, 0])
        let first = IngeekBLEFrame(messageID: 0x90, unicode: 0xf2, declaredBodyLength: 38, serial: 900,
                                  observedPayload: prefix + content.prefix(16)).encodeObservedPacket()
        let last = IngeekBLEFrame(messageID: 0x90, unicode: 1, declaredBodyLength: 22, serial: 900,
                                 observedPayload: prefix + content.dropFirst(16)).encodeObservedPacket()
        XCTAssertNil(try query.observe(first)); XCTAssertFalse(query.completed)
        XCTAssertEqual(try query.observe(last)?.raw, hello())
        XCTAssertTrue(query.completed)
    }
    func testErrorsAndResourceBoundsDoNotComplete() throws {
        var query = try IngeekInformationQuery(serial: 7, maximumWriteLength: 20)
        XCTAssertThrowsError(try query.observe(response(serial: 7, error: 9)))
        XCTAssertFalse(query.completed)
        XCTAssertThrowsError(try query.observe(Data(repeating: 0, count: 3001)))
        XCTAssertThrowsError(try query.observe(Data([0x90])))
        XCTAssertThrowsError(try IngeekInformationQuery(serial: 0, maximumWriteLength: 20))
        XCTAssertThrowsError(try IngeekInformationQuery(serial: 32768, maximumWriteLength: 20))
        XCTAssertThrowsError(try IngeekInformationQuery(serial: 1, maximumWriteLength: 7))
    }
}
