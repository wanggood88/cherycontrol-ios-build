import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import CheryWidgetStore

final class WidgetCustomizationTests: XCTestCase {
    func testOrderIsPreservedAndDuplicatesAreRemoved() {
        XCTAssertEqual(WidgetLayoutPolicy.unique(["airOn", "refresh", "lock", "airOn", "receipt"]), ["airOn", "refresh", "lock", "receipt"])
        XCTAssertEqual(WidgetLayoutPolicy.unique([]), [])
        XCTAssertEqual(WidgetLayoutPolicy.capacity(small: true, large: false), 4)
        XCTAssertEqual(WidgetLayoutPolicy.capacity(small: false, large: false), 8)
        XCTAssertEqual(WidgetLayoutPolicy.capacity(small: false, large: true), 14)
        XCTAssertEqual(WidgetLayoutPolicy.columns(count: 1, small: false), 1)
        XCTAssertEqual(WidgetLayoutPolicy.columns(count: 8, small: false), 4)
        XCTAssertEqual(WidgetLayoutPolicy.columns(count: 4, small: true), 2)
    }
    func testPortableLayoutOverridesSelectionWithoutInventingActions() {
        let allowed: Set<String> = ["lock", "airOn", "refresh", "receipt"]
        XCTAssertEqual(WidgetLayoutPolicy.commands(selection: ["lock"], code: "airOn,refresh,lock,airOn", allowed: allowed), ["airOn", "refresh", "lock"])
        XCTAssertEqual(WidgetLayoutPolicy.commands(selection: ["lock"], code: "-", allowed: allowed), [])
        XCTAssertEqual(WidgetLayoutPolicy.commands(selection: ["lock"], code: "unknown,lock", allowed: allowed), [])
        XCTAssertEqual(WidgetLayoutPolicy.commands(selection: ["receipt", "lock"], code: "", allowed: allowed), ["receipt", "lock"])
        XCTAssertEqual(WidgetLayoutPolicy.commands(selection: ["lock"], code: String(repeating: "x", count: 513), allowed: allowed), [])
    }
    func testStickerPreservesBoundedPNGAndRejectsBadPayloads() throws {
        let data = try png(width: 256, height: 128)
        let code = WidgetStickerCode.prefix + data.base64EncodedString()
        XCTAssertEqual(WidgetStickerCode.imageData(code), data)
        XCTAssertNil(WidgetStickerCode.imageData("https://example.com/car.png"))
        XCTAssertNil(WidgetStickerCode.imageData(WidgetStickerCode.prefix + "bad!"))
        XCTAssertNil(WidgetStickerCode.imageData(WidgetStickerCode.prefix + Data("not a PNG".utf8).base64EncodedString()))
        XCTAssertNil(WidgetStickerCode.imageData(WidgetStickerCode.prefix + String(repeating: "A", count: 20000)))
        XCTAssertNil(WidgetStickerCode.imageData(WidgetStickerCode.prefix + (try png(width: 257, height: 1)).base64EncodedString()))
        XCTAssertTrue(WidgetStickerCode.validPNG(try png(width: 1024, height: 1), maxDimension: 1024))
        XCTAssertFalse(WidgetStickerCode.validPNG(try png(width: 1025, height: 1), maxDimension: 1024))
    }
    private func png(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let result = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return result as Data
    }
}
