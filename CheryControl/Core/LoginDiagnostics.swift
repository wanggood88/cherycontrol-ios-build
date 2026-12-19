import CheryVehicleSDK
import Foundation

public struct PasswordLoginFailure: LocalizedError, Sendable {
    public enum Stage: String, Sendable {
        case encryption = "获取密码加密参数"
        case password = "账号密码校验"
        case smsRequest = "请求短信验证码"
        case smsLogin = "短信验证码校验"
    }
    public let stage: Stage
    public let httpStatus: Int
    public let businessCode: String
    public let serverMessage: String
    public init(stage: Stage, httpStatus: Int, businessCode: String, serverMessage: String) {
        self.stage = stage
        self.httpStatus = httpStatus
        self.businessCode = String(businessCode.prefix(32))
        self.serverMessage = Self.sanitize(serverMessage)
    }
    public var errorDescription: String? {
        var lines = [stage.rawValue + "失败"]
        if !serverMessage.isEmpty { lines.append(serverMessage) }
        lines.append("HTTP \(httpStatus)" + (businessCode.isEmpty ? "" : " · 业务码 \(businessCode)"))
        return lines.joined(separator: "\n")
    }
    public func redacting(phone: String, password: String = "", code: String = "") -> PasswordLoginFailure {
        var safe = serverMessage
        for value in [phone, password, code] where !value.isEmpty { safe = safe.replacingOccurrences(of: value, with: "[已隐藏]") }
        return PasswordLoginFailure(stage: stage, httpStatus: httpStatus, businessCode: businessCode, serverMessage: safe)
    }
    private static func sanitize(_ value: String) -> String {
        var safe = value.replacingOccurrences(of: "(?i)(password|access_token|refresh_token|authorization|token)\\s*[:=]\\s*[^\\s,;]+", with: "$1=[已隐藏]", options: .regularExpression)
        safe = safe.replacingOccurrences(of: "(?<![0-9])1[0-9]{10}(?![0-9])", with: "[手机号已隐藏]", options: .regularExpression)
        safe = safe.replacingOccurrences(of: "[A-Za-z0-9_+=/.-]{48,}", with: "[已隐藏]", options: .regularExpression)
        safe = safe.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == "\n" }.map(String.init).joined()
        return String(safe.prefix(280))
    }
}

/// The SDK intentionally retains business codes only. Preserve a small, sanitized login
/// explanation in the host for password and SMS authentication.
/// Never log requests, decrypted credentials, tokens, or complete response bodies.
public struct PasswordLoginDiagnosticsTransport: HTTPTransport {
    private let base: any HTTPTransport
    public init(base: any HTTPTransport = URLSessionTransport()) { self.base = base }
    public func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        let response = try await base.request(method: method, url: url, headers: headers, body: body, timeout: timeout)
        let stage: PasswordLoginFailure.Stage
        switch url.path {
        case "/api/v1/common/secret": stage = .encryption
        case "/api/v1/uaa/mobile/token/secret/app": stage = .password
        case "/api/v1/common/mobile/sms": stage = .smsRequest
        case "/api/v1/uaa/mobile/mobile-code-login": stage = .smsLogin
        default: return response
        }
        let json = (try? JSON.parse(response.body)) ?? .null
        let code = json["status"] == .null ? json["code"].text : json["status"].text
        guard !(200..<300).contains(response.status) || (!code.isEmpty && code != "200") else { return response }
        let message = ["message", "msg", "error_description", "description"]
            .compactMap { key -> String? in if case .string(let text) = json[key], !text.isEmpty { return text }; return nil }
            .first ?? "服务端未提供具体说明"
        throw PasswordLoginFailure(stage: stage, httpStatus: response.status, businessCode: code, serverMessage: message)
    }
}
