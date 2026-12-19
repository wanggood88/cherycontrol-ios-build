import XCTest
@testable import CheryVehicleSDK
private struct CaptchaHTTP:HTTPTransport {
 let body:String
 func request(method:String,url:URL,headers:[String:String],body:String?,timeout:TimeInterval) async throws -> HTTPResponse {
  XCTAssertEqual(method,"POST");XCTAssertEqual(body,"{}");XCTAssertEqual(headers["Authorization"],"Bearer synthetic");XCTAssertEqual(url.absoluteString,"https://helper.example/v1/captcha/solve")
  return HTTPResponse(status:200,body:self.body)
 }
}
final class CaptchaSolverTests:XCTestCase {
 func testBoundOneUse() async throws {
  let s=try CaptchaSolver(baseURL:URL(string:"https://helper.example")!,token:"synthetic",transport:CaptchaHTTP(body:#"{"status":200,"data":{"platform":4,"ticket":"synthetic-ticket","randstr":"synthetic"}}"#))
  let t=try await s.solve(phone:"10000000000");XCTAssertThrowsError(try t.consume(phone:"10000000001"));XCTAssertEqual(try t.consume(phone:"10000000000")["scene"].text,"nc_register_h5");XCTAssertThrowsError(try t.consume(phone:"10000000000"))
  let old=try CaptchaTicket(phone:"10000000000",proof:.object(["platform":.number(4),"ticket":.string("synthetic"),"randstr":.string("synthetic")]),started:ProcessInfo.processInfo.systemUptime-121);XCTAssertThrowsError(try old.consume(phone:"10000000000"))
 }
 func testRejectInvalid() async throws {
  for u in ["http://helper.example","https://u@helper.example","https://helper.example?q=x"] {XCTAssertThrowsError(try CaptchaSolver(baseURL:URL(string:u)!,token:"synthetic"))}
  let s=try CaptchaSolver(baseURL:URL(string:"https://helper.example")!,token:"synthetic",transport:CaptchaHTTP(body:#"{"status":200,"data":{"platform":true,"ticket":"synthetic","randstr":"synthetic"}}"#));do{_=try await s.solve(phone:"10000000000");XCTFail("invalid proof")}catch{}
 }
}
