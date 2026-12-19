import XCTest
@testable import CheryBLEKeySDK

final class IngeekBLETargetTests: XCTestCase {
    func testRawBytesProduceSDKTypeTwoAdvertisement() throws {
        let target = try IngeekBLETarget(rawIdentifier: "00:11:22:33:44:55", advertisedSuffix: "chr48f4634d1002")
        XCTAssertEqual(target.rawIdentifier, "001122334455")
        XCTAssertEqual(target.advertisedName, "CHR48F4634D1002")
        // Reusing the advertised hash as the raw ID would hash it twice.
        XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: target.advertisedSuffix,
                                                advertisedSuffix: target.advertisedSuffix)) { error in
            XCTAssertEqual(error as? IngeekBLETarget.ValidationError, .advertisementMismatch)
        }
    }

    func testASCIIWhitespaceAndMACFormatsNormalizeToTheSameRawBytes() throws {
        for raw in ["001122334455", "  001122334455\n", "\t00:11:22:33:44:55 ", "00-11-22-33-44-55"] {
            let target = try IngeekBLETarget(rawIdentifier: raw, advertisedSuffix: " chr48f4634d1002\n")
            XCTAssertEqual(target.rawIdentifier, "001122334455")
            XCTAssertEqual(target.advertisedSuffix, "48F4634D1002")
        }
    }

    func testInvalidIdentifiersAndMalformedMACsAreRejected() {
        for raw in ["", "  ", "LVVTEST0000000001", "00112233445Z", "00112233445566", "00:1122:33:44:55", "00:11-22:33:44:55", ":001122334455", "00:11:22:33:44:55:", "00 11 22 33 44 55", "0011223344\u{0000}5"] {
            XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: raw, advertisedSuffix: "48F4634D1002")) { error in
                XCTAssertEqual(error as? IngeekBLETarget.ValidationError, .invalidIdentifier)
            }
        }
        for suffix in ["", " ", "CHR", "48F4634D100", "48F4634D100Z", "48:F4:63:4D:10:02"] {
            XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: "001122334455", advertisedSuffix: suffix))
        }
    }

    func testUnicodeLookalikesCannotBecomeAnASCIIIdentifier() {
        for raw in ["００１１２２３３４４５５", "00112233445Ａ", "ﬀﬀﬀﬀﬀﬀ", "\u{00A0}001122334455", "001122\u{200B}334455"] {
            XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: raw, advertisedSuffix: "48F4634D1002"))
        }
        for suffix in ["４８Ｆ４６３４Ｄ１００２", "CHR48F4634D100２", "\u{00A0}48F4634D1002"] {
            XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: "001122334455", advertisedSuffix: suffix))
        }
    }

    func testWrongVehicleIsRejectedInsteadOfConnectingToAnotherTarget() {
        XCTAssertThrowsError(try IngeekBLETarget(rawIdentifier: "001122334455", advertisedSuffix: "FFFFFFFFFFFF")) { error in
            XCTAssertEqual(error as? IngeekBLETarget.ValidationError, .advertisementMismatch)
        }
    }

    func testDescriptionsDoNotExposeVehicleIdentifiers() throws {
        let target = try IngeekBLETarget(rawIdentifier: "001122334455", advertisedSuffix: "48F4634D1002")
        for text in [String(describing: target), String(reflecting: target)] {
            XCTAssertFalse(text.contains(target.rawIdentifier))
            XCTAssertFalse(text.contains(target.advertisedSuffix))
            XCTAssertTrue(text.contains("redacted"))
        }
    }
}
