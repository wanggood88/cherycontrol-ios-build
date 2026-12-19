import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class TyreThemeTests: XCTestCase {
    func testPressureUnitsAndWheelPositions() {
        let tyres = TyreReading.from(.object([
            "leftFrontTyrekPa": .number(246), "rightFrontTyrekPa": .number(250),
            "leftRearTyrekPa": .number(255), "rightRearTyrekPa": .number(0),
            "lFrontTyreTemp": .number(9), "rFrontTyreTemp": .number(11),
            "lRearTyreTemp": .number(12), "rRearTyreTemp": .number(0)
        ]))
        XCTAssertEqual(tyres.map(\.title), ["左前", "右前", "左后", "右后"])
        XCTAssertEqual(tyres[0].pressureText(unit: .kPa), "246.0")
        XCTAssertEqual(tyres[0].pressureText(unit: .bar), "2.5")
        XCTAssertEqual(tyres[2].pressureText(unit: .kPa), "255.0")
        XCTAssertEqual(tyres[3].pressureText(unit: .kPa), "0.0")
        XCTAssertEqual(tyres[3].temperatureText, "0 ℃")
        XCTAssertEqual(tyres[0].temperatureText, "9 ℃")
    }
    func testMissingInvalidAndLegacyBarUnits() {
        let missing = TyreReading.from(.object(["lFrontTyre": .number(2.6)]))
        XCTAssertEqual(missing[0].pressureText(unit: .kPa), "260.0")
        let invalid = TyreReading.from(.object(["leftFrontTyrekPa": .number(65535), "rightFrontTyrekPa": .string("0xFF"), "lFrontTyreTemp": .number(255), "lRearTyreTemp": .number(-10)]))
        XCTAssertNil(invalid[0].pressureKPa)
        XCTAssertNil(invalid[1].pressureKPa)
        XCTAssertNil(invalid[0].temperatureCelsius)
        XCTAssertEqual(invalid[2].temperatureText, "-10 ℃")
        XCTAssertEqual(invalid[0].pressureText(unit: .bar), "—")
    }
    func testLegacyLogFourWheelsAndExplicitUnitPriority() {
        let raw: JSON = .object([
            "lFrontTyre": .string("2.5"), "rFrontTyre": .number(2.4),
            "lRearTyre": .number(2.5), "rRearTyre": .string("2.4"),
            "lFrontTyreTemp": .number(6), "rFrontTyreTemp": .number(6),
            "lRearTyreTemp": .number(6), "rRearTyreTemp": .number(5)])
        let tyres = VehicleSnapshot(from: raw).tyres
        XCTAssertEqual(tyres.map { $0.pressureText(unit: .kPa) }, ["250.0", "240.0", "250.0", "240.0"])
        XCTAssertEqual(tyres.map { $0.pressureText(unit: .bar) }, ["2.5", "2.4", "2.5", "2.4"])
        XCTAssertEqual(tyres.map { $0.temperatureText }, ["6 ℃", "6 ℃", "6 ℃", "5 ℃"])
        for invalid: JSON in [.number(255), .number(65535), .number(-1), .string("0xFF"), .string("NaN")] {
            XCTAssertNil(TyreReading.from(.object(["lFrontTyre": invalid]))[0].pressureKPa)
        }
        XCTAssertEqual(TyreReading.from(.object(["leftFrontTyrekPa": .number(246), "lFrontTyre": .number(2.5)]))[0].pressureKPa, 246)
        XCTAssertNil(TyreReading.from(.object(["leftFrontTyrekPa": .number(65535), "lFrontTyre": .number(2.5)]))[0].pressureKPa)
    }
    func testLongDecimalPressureIsRoundedAfterUnitConversion() {
        let tyres = TyreReading.from(.object(["lFrontTyre": .number(2.499999999), "rightFrontTyrekPa": .number(246.666666)]))
        XCTAssertEqual(tyres[0].pressureText(unit: .bar), "2.5")
        XCTAssertEqual(tyres[0].pressureText(unit: .kPa), "250.0")
        XCTAssertEqual(tyres[1].pressureText(unit: .bar), "2.5")
        XCTAssertEqual(tyres[1].pressureText(unit: .kPa), "246.7")
    }
    func testThemeHexValidationAndButtonContrast() throws {
        let rgb = try XCTUnwrap(ThemeRGB(hex: " #9ef0b5 "))
        XCTAssertEqual(rgb.hex, ThemeRGB.defaultHex)
        XCTAssertEqual(rgb.red, 158.0 / 255, accuracy: 0.000001)
        XCTAssertTrue(rgb.usesDarkText)
        XCTAssertFalse(try XCTUnwrap(ThemeRGB(hex: "000000")).usesDarkText)
        XCTAssertTrue(try XCTUnwrap(ThemeRGB(hex: "FFFFFF")).usesDarkText)
        for hex in ["", "FFF", "#GGFFFF", "##ABCDEF", "12345678", "12345\n6"] { XCTAssertNil(ThemeRGB(hex: hex)) }
    }
}
