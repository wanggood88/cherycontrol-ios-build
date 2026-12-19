import XCTest
@testable import CheryVehicleSDK
final class VehicleHealthTests:XCTestCase {
 func subset(_ expected:JSON,_ actual:JSON){if let object=expected.object {for(k,v)in object{XCTAssertNotNil(actual.object?[k]);subset(v,actual[k])}}else if let a=expected.array{XCTAssertEqual(a.count,actual.array?.count);for(i,v)in a.enumerated(){if let other=actual.array,i<other.count{subset(v,other[i])}}}else{XCTAssertEqual(expected,actual)}}
 func testSharedVectors()throws{let f=try JSON.parse(String(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("vehicle_health_vectors.json")));for c in f["valid"].array!{let m=c["mapping"].object!.mapValues{$0.text};subset(c["expected"],try VehicleHealth.normalize(c["raw"],protocolName:c["protocol"].text,batteryMapping:m))};for c in f["invalid"].array!{XCTAssertThrowsError(try VehicleHealth.normalize(c["raw"],protocolName:c["protocol"].text,batteryMapping:c["mapping"].object!.mapValues{$0.text}))}}
}
