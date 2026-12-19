import XCTest
@testable import CheryBLEKeySDK
final class IngeekAttributeConfigurationTests: XCTestCase {
    func hello(mask: UInt16) throws -> IngeekVehicleHello {
        var data = Data(repeating:0,count:30)
        data[2] = UInt8(mask >> 8);data[3] = UInt8(mask & 255)
        data[4] = 1;data[5] = 1;data[17] = 1;data[18] = 2
        data[23] = 0x32;data[24] = 0x11;data[25] = 1
        return try IngeekVehicleHello(vehicleHello:data)
    }
    func testObservedMaskDoesNotOverrideKnownHostConfig() throws {
        let info = try hello(mask:0x0003)
        XCTAssertTrue(info.syncSecurityKit);XCTAssertTrue(info.syncCommunicationVersion)
        XCTAssertFalse(info.syncLocationAlgorithmVersion);XCTAssertFalse(info.syncProtocolVersion)
        XCTAssertNil(info.synchronizedLocationType);XCTAssertNil(info.synchronizedAdvertisingType)
        XCTAssertEqual(info.locationType,3);XCTAssertEqual(info.advertisingType,2)
        let host = IngeekAttributeConfiguration(locationType:2,advertisingType:1)
        XCTAssertEqual(host.fillingUnspecified(from:info),host)
        XCTAssertEqual(IngeekAttributeConfiguration().fillingUnspecified(from:info),IngeekAttributeConfiguration())
    }
    func testEnabledAttributesFillOnlyZeroValues() throws {
        let info = try hello(mask:0x0103)
        let effective = IngeekAttributeConfiguration(locationType:2).fillingUnspecified(from:info)
        XCTAssertEqual(effective.locationType,2)
        XCTAssertEqual(effective.advertisingType,2)
        XCTAssertEqual(effective.personalizationType,1)
        XCTAssertEqual(effective.rtcCalibrationType,1)
        XCTAssertEqual(info.synchronizedLocationType,3)
    }
    func testExplicitHostPresetsKeepProfileSyncDisabledAndOverrideRawHello() throws {
        let synchronized=try hello(mask:0x0103),unsynchronized=try hello(mask:0x0003)
        let expected: [(IngeekAndroidHostPreset,UInt8,UInt8)] = [(.singlePeripheral,2,1),(.multiPeripheral,3,2),(.selfCalibratingMultiPeripheral,6,3)]
        for (preset,location,advertising) in expected {
            XCTAssertEqual(preset.gattVersion,1)
            XCTAssertEqual(preset.attributes.locationType,location)
            XCTAssertEqual(preset.attributes.advertisingType,advertising)
            XCTAssertEqual(preset.attributes.personalizationType,1)
            XCTAssertEqual(preset.attributes.rtcCalibrationType,1)
            XCTAssertEqual(preset.attributes.fillingUnspecified(from:synchronized),preset.attributes)
            XCTAssertEqual(preset.attributes.fillingUnspecified(from:unsynchronized),preset.attributes)
        }
    }

    func testClassicProbeRequiresSynchronizedSupportedSuiteAndVersion() throws {
        XCTAssertTrue(try hello(mask:0x0003).allowsRecoveredClassicProbe)
        XCTAssertFalse(try hello(mask:0x0000).allowsRecoveredClassicProbe)
        XCTAssertFalse(try hello(mask:0x0001).allowsRecoveredClassicProbe)
        XCTAssertFalse(try hello(mask:0x0002).allowsRecoveredClassicProbe)
        var raw=try hello(mask:0x0003).raw
        raw[4]=2
        XCTAssertFalse(try IngeekVehicleHello(vehicleHello:raw).allowsRecoveredClassicProbe)
        raw[4]=1;raw[5]=2
        XCTAssertFalse(try IngeekVehicleHello(vehicleHello:raw).allowsRecoveredClassicProbe)
        raw[5]=1;raw[6]=1
        XCTAssertFalse(try IngeekVehicleHello(vehicleHello:raw).allowsRecoveredClassicProbe)
    }

}
