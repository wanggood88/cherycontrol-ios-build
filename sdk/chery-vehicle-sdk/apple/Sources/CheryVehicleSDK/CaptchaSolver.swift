import Foundation
/// Private HTTPS helper. Phone and account credentials never leave this SDK for the helper.
public struct CaptchaSolver: Sendable, CustomStringConvertible {
 private let endpoint:URL,token:String,transport:any HTTPTransport
 public var description:String {"CaptchaSolver([redacted])"}
 public init(baseURL:URL,token:String,transport:any HTTPTransport=URLSessionTransport()) throws {
  guard let u=URLComponents(url:baseURL,resolvingAgainstBaseURL:false),u.scheme=="https",u.host?.isEmpty==false,(u.port==nil || (1...65535).contains(u.port!)),u.user==nil,u.password==nil,u.query==nil,u.fragment==nil,!token.isEmpty,token.unicodeScalars.allSatisfy({$0.value>=33 && $0.value<=126}) else {throw CheryError.invalidInput}
  self.endpoint=baseURL.appendingPathComponent("v1/captcha/solve");self.token=token;self.transport=transport
 }
 public func solve(phone:String) async throws -> CaptchaTicket {
  guard phone.range(of:#"^[0-9]{11}$"#,options:.regularExpression) != nil,phone.count==11 else {throw CheryError.invalidInput}
  let start=ProcessInfo.processInfo.systemUptime
  let r=try await transport.request(method:"POST",url:endpoint,headers:["Authorization":"Bearer "+token,"Content-Type":"application/json"],body:"{}",timeout:30)
  guard r.status==200,r.body.utf8.count<=65536 else {throw CheryError.transport}
  let value=try JSON.parse(r.body);guard value["status"] == .number(200) else {throw CheryError.invalidInput}
  return try CaptchaTicket(phone:phone,proof:value["data"],started:start)
 }
}
public final class CaptchaTicket: @unchecked Sendable, CustomStringConvertible {
 private let lock=NSLock(),phone:String,deadline:Double;private var proof:JSON?
 public var description:String {"CaptchaTicket([redacted])"}
 internal init(phone:String,proof:JSON,started:Double)throws {
  guard var p=proof.object,p["platform"] == .number(4) else {throw CheryError.invalidInput}
  for (k,limit) in [("ticket",16384),("randstr",1024)] {guard case .string(let v)=p[k],!v.isEmpty,v.utf8.count<=limit,!v.unicodeScalars.contains(where:{$0.value<33 || $0.value==127}) else {throw CheryError.invalidInput}}
  guard !p["ticket"]!.text.hasPrefix("terror_"),!p["ticket"]!.text.hasPrefix("trerror_"),(p["ret"]==nil || p["ret"] == .number(0)),(p["errorCode"]==nil || p["errorCode"] == .number(0)) else {throw CheryError.invalidInput}
  for (k,v) in [("appkey",SliderSession.appkey),("scene",SliderSession.scene)] {guard p[k]==nil || p[k] == .string(v) else {throw CheryError.invalidInput};p[k] = .string(v)}
  let result=JSON.object(p);guard try result.compact().utf8.count<=32768 else {throw CheryError.invalidInput}
  self.phone=phone;deadline=started+120;self.proof=result
 }
 public func consume(phone:String)throws->JSON {lock.lock();defer{lock.unlock()};guard phone==self.phone,ProcessInfo.processInfo.systemUptime<deadline,let p=proof else {throw CheryError.invalidInput};proof=nil;return p}
}
public extension CheryClient {
 func sendSMSCode(phone:String,solver:CaptchaSolver) async throws -> JSON {let t=try await solver.solve(phone:phone);return try await sendSMSCode(phone:phone,slideVerifyParam:t.consume(phone:phone))}
}
