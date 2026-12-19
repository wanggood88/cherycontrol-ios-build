import CommonCrypto
import Foundation

public struct QQLoginError: Error, CustomStringConvertible, Sendable {
  public let code: String
  public let message: String
  public var description: String { "QQ login service \(code): \(message)" }
}

/// QQ 1.0.11 Android-compatible login protocol. Constants are client interoperability values.
enum QQLoginProtocol {
  static let base = "https://qq-app.mychery.com"
  static let imagePath = "/iapp/user/generateValidateCode"
  static let smsPath = "/iapp/user/sms/send/withImage"
  static let loginPath = "/iapp/user/loginWithBody2"
  static let key = Data(base64Encoded: "nikj4liDc4IWcEpxphgq6A==")!
  static let iv = Data(base64Encoded: "vnSIJRf1/meurpKBZZcddA==")!
  static let signingKey = "2ae4aaf29c920987e3b8a82a635e3cf96b4bf9115fd510fc8439735d66a5ed40"
  static func clean(_ value: String) -> Bool {
    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
  }
  static func validatePhone(_ value: String) throws {
    guard value.utf8.count == 11, value.range(of: "^[0-9]{11}$", options: .regularExpression) != nil else {
      throw CheryError.invalidInput
    }
  }
  static func encrypt(_ value: String) throws -> String {
    value.isEmpty ? value : try ProtocolCrypto.aes(value, key: key, iv: iv).base64EncodedString()
  }
  static func imageBody(_ phone: String) throws -> [String: JSON] {
    try validatePhone(phone)
    return ["phone": .string(try encrypt(phone)), "smsType": .number(3)]
  }
  static func smsBody(_ phone: String, _ answer: String) throws -> [String: JSON] {
    try validatePhone(phone)
    guard clean(answer), answer.count <= 32, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw CheryError.invalidInput
    }
    return ["phone": .string(try encrypt(phone)), "type": .number(3), "imageCode": .string(answer)]
  }
  static func loginBody(_ phone: String, _ code: String) throws -> [String: JSON] {
    try validatePhone(phone)
    guard (4...8).contains(code.utf8.count), code.utf8.allSatisfy({ (48...57).contains($0) }) else {
      throw CheryError.invalidInput
    }
    return ["account": .string(try encrypt(phone)), "code": .string(try encrypt(code)), "loginType": .string("1")]
  }
  static func headers(_ path: String, _ body: [String: JSON], deviceID: String,
                      timestamp: String? = nil, nonce: String? = nil) throws -> [String: String] {
    guard clean(deviceID) else { throw CheryError.invalidInput }
    let stamp = timestamp ?? String(Int64(Date().timeIntervalSince1970 * 1000))
    let id = nonce ?? String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(10))
    var fields = body.mapValues { $0.text }
    fields["device-id"] = deviceID; fields["timestamp"] = stamp; fields["nonce"] = id
    let canonical = fields.keys.sorted().map { $0 + "=" + fields[$0]! }.joined(separator: "&") + "&key=" + signingKey
    let bytes = Data(canonical.utf8)
    var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
    _ = bytes.withUnsafeBytes { CC_MD5($0.baseAddress, CC_LONG(bytes.count), &digest) }
    return ["device-id": deviceID, "timestamp": stamp, "nonce": id,
      "sign": digest.map { String(format: "%02X", $0) }.joined(), "url": path,
      "app-brand": "QQ", "TENANT-ID": "100001", "platform": "7", "app-v": "1.0.11",
      "firstRegisterPlatform": "APP", "Accept-Language": "zh_CN", "channel": "",
      "dev-model": "CheryVehicleSDK", "brand": "generic", "manufacturer": "generic",
      "Time-Zone": "Asia/Shanghai", "Content-Type": "application/json",
      "tlogTraceId": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()]
  }
}
