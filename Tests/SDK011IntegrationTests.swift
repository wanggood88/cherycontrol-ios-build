import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class SDK011IntegrationTests: XCTestCase {
    func vehicle(_ platform: String) throws -> Vehicle { try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "测试车辆", platform: platform) }
    func testSeatEditorsMatchPlatformAndGrades() throws {
        XCTAssertTrue(ControlParameterOptions.seatKeys(platform: "0").contains("thrLeftSeatHeating"))
        XCTAssertFalse(ControlParameterOptions.seatKeys(platform: "1").contains("thrLeftSeatHeating"))
        XCTAssertTrue(ControlParameterOptions.seatKeys(platform: "1").contains("blSeatAiry"))
        XCTAssertFalse(ControlParameterOptions.seatKeys(platform: "2").contains("blSeatAiry"))
        XCTAssertTrue(ControlParameterOptions.seatKeys(platform: "2").contains("mSeatAiry"))
        XCTAssertEqual(ControlParameterOptions.choices(action: "seat", key: "mSeatHeating")?.map { $0.1 }, ["关闭", "低档", "中档", "高档"])
        for platform in ["0", "1", "2"] {
            XCTAssertNoThrow(try ControlLibrary.validate(.init(title: "主驾加热", action: "seat", parameters: ["mSeatHeating":.string("2")]), vehicle: vehicle(platform)))
        }
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "后排通风", action: "seat", parameters: ["blSeatAiry":.string("1")]), vehicle: vehicle("2")))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "错误档位", action: "seat", parameters: ["mSeatHeating":.string("4")]), vehicle: vehicle("0")))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "定时", action: "seat", parameters: ["mSeatHeating":.string("1"),"times":.number(15)]), vehicle: vehicle("2")))
    }
    func testNamedSTSPFeaturesNeverLeakPlatformsOrRawFields() throws {
        let action = STSPFeatureOptions.prefix + "rapid_cool"
        for platform in ["0", "1", "zhiyun", "qq", ""] {
            XCTAssertFalse(ControlLibrary.allows(action, vehicle: try vehicle(platform)))
        }
        let car = try vehicle("2")
        XCTAssertNoThrow(try ControlLibrary.validate(.init(title: "降温", action: action, parameters: ["enabled":.number(1)]), vehicle: car))
        for parameters: [String: JSON] in [["enabled":.string("1")], ["enabled":.number(2)], ["enabled":.number(1),"code":.string("anything")]] {
            XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "无效", action: action, parameters: parameters), vehicle: car))
        }
        XCTAssertFalse(ControlLibrary.allows(STSPFeatureOptions.prefix + "scene_control", vehicle: car))
        let limit = STSPFeatureOptions.prefix + "charge_limit"
        XCTAssertNoThrow(try ControlLibrary.validate(.init(title: "充电上限", action: limit, parameters: ["soc":.number(80)]), vehicle: car))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "充电上限", action: limit, parameters: ["soc":.number(101)]), vehicle: car))
        XCTAssertTrue(STSPFeatureOptions.hint(limit)?.contains("立即启动充电") == true)
        let light = STSPFeatureOptions.prefix + "welcome_light"
        XCTAssertNoThrow(try ControlLibrary.validate(.init(title: "关闭迎宾", action: light, parameters: ["enabled":.number(0),"mode":.number(2)]), vehicle: car))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "开启迎宾", action: light, parameters: ["enabled":.number(1)]), vehicle: car))
    }
    func testFirstOpenPerBuildWaitsForIdleAndDoesNotRepeat() {
        let identity = SupporterPresentationPolicy.identity(version: "0.5.13", build: "142")
        func show(last: String = "", active: Bool = true, busy: Bool = false, alert: Bool = false, demo: Bool = false) -> Bool {
            SupporterPresentationPolicy.shouldPresent(current: identity, lastPresented: last, isActive: active, isBusy: busy, hasAlert: alert, isDemo: demo)
        }
        XCTAssertTrue(show())
        XCTAssertFalse(show(last: identity))
        XCTAssertTrue(show(last: "0.5.13(141)"))
        XCTAssertFalse(show(active: false)); XCTAssertFalse(show(busy: true)); XCTAssertFalse(show(alert: true)); XCTAssertFalse(show(demo: true))
    }
    func testSTSPHealthAndWarningRetainZerosAndConvertBar() {
        let raw: JSON = .object(["lfbfPsi":.string("2.466666"), "rhbfPsi":.number(0), "leftFrontTireTemperature":.number(0)])
        let tyres = TyreReading.from(raw, protocolName: "stsp")
        XCTAssertEqual(tyres[0].pressureText(unit: .bar), "2.5")
        XCTAssertEqual(tyres[1].pressureText(unit: .bar), "0.0")
        XCTAssertEqual(tyres[0].temperatureText, "0 ℃")
        let alarm = TyreReading.from(.object(["leftFrontTyrekPa":.number(246),"lFrontTyreCall":.string("2")]), protocolName: "dtsp")
        XCTAssertEqual(alarm[0].pressureText(unit: .bar), "2.5")
        XCTAssertEqual(alarm[0].warning, true)
    }
}
