import XCTest
private final class SliderClock:@unchecked Sendable {private let lock=NSLock();private var time:Double=0;func now()->Double{lock.lock();defer{lock.unlock()};return time};func expire(){lock.lock();time=300;lock.unlock()}}
@testable import CheryVehicleSDK
final class SliderTests:XCTestCase {
 func vectors()throws->JSON {try JSON.parse(String(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("slider_vectors.json")))}
 func testVectors()throws {let v=try vectors();for c in v["cases"].array ?? [] {let s=try SliderSession(phone:v["phone"].text);let url=URL(string:c["source"].text)!;if c["result"].text=="error" {XCTAssertThrowsError(try s.acceptMessage(c["message"].text,sourceURL:url),c["name"].text)} else {XCTAssertEqual(try s.acceptMessage(c["message"].text,sourceURL:url),c["result"].text)}}}
 func testOneUseAndCancel()throws {let v=try vectors();let c=v["cases"].array![0];let s=try SliderSession(phone:v["phone"].text);XCTAssertFalse(try s.descriptor().compact().contains(v["phone"].text));try s.acceptMessage(c["message"].text,sourceURL:URL(string:c["source"].text)!);XCTAssertThrowsError(try s.consume(phone:v["other_phone"].text));let proof=try s.consume(phone:v["phone"].text);XCTAssertEqual(proof["scene"].text,"nc_register_h5");XCTAssertThrowsError(try s.consume(phone:v["phone"].text));s.cancel();XCTAssertEqual(s.status,"consumed")}
 func testExpiry()throws {let v=try vectors();let c=v["cases"].array![0];let clock=SliderClock();let s=try SliderSession(phone:v["phone"].text,clock:{clock.now()});try s.acceptMessage(c["message"].text,sourceURL:URL(string:c["source"].text)!);clock.expire();XCTAssertEqual(s.status,"expired");XCTAssertThrowsError(try s.consume(phone:v["phone"].text))}
}

extension SliderTests {
 func testLightweightBinding()throws {
  let v=try JSON.parse(String(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("slider_lightweight_vectors.json")))
  for source in (v["native_sources"].array ?? [])+[v["loopback_source"]] {
   let s=try SliderSession(phone:v["phone"].text),url=URL(string:source.text)!
   let page=try s.prepareLightweight(sourceURL:url);let script=page["bootstrap_script"].text
   let nonce=script.components(separatedBy:"window.__CHERY_SLIDER_NONCE__=")[1].dropLast(2)
   let n=try JSON.parse(String(nonce));XCTAssertFalse(page["html"].text.contains(v["phone"].text));XCTAssertTrue(page["html"].text.contains(n.text))
   let message=try JSON.object(["method":.string("sliderCaptcha"),"bridge_nonce":n,"data":v["proof"]]).compact()
   XCTAssertThrowsError(try s.acceptMessage(message,sourceURL:URL(string:SliderSession.pageURL)!))
   XCTAssertThrowsError(try s.acceptMessage(message.replacingOccurrences(of:n.text,with:"wrong"),sourceURL:url))
   XCTAssertEqual(try s.acceptMessage(message,sourceURL:url),"verified");let p=try s.consume(phone:v["phone"].text);XCTAssertEqual(p["bridge_nonce"],.null);XCTAssertThrowsError(try s.consume(phone:v["phone"].text))
  }
  for source in v["invalid_sources"].array ?? [] {let s=try SliderSession(phone:v["phone"].text);XCTAssertThrowsError(try s.prepareLightweight(sourceURL:URL(string:source.text)!))}
 }
}
