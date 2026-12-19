import CheryVehicleSDK
import Foundation

/// A known rejection can release the resend guard, but a rate limit never does.
public enum SMSRequestFailurePolicy {
    public enum Outcome: Equatable { case rateLimited, rejected, uncertain }

    /// Only an explicit, definitive rejection of the SMS request can request a slider.
    /// A generic 400/5001, transport failure, SMS-code error or rate limit is not enough.
    public static func requiresSlider(for error: Error) -> Bool {
        guard let failure = error as? PasswordLoginFailure, failure.stage == .smsRequest,
              [200, 400, 403, 422].contains(failure.httpStatus),
              failure.httpStatus != 200 || (!failure.businessCode.isEmpty && failure.businessCode != "200"),
              !isRateLimited(failure) else { return false }
        let message = failure.serverMessage.lowercased()
        let names = ["滑块", "滑动验证", "滑动校验", "图形验证码", "人机验证", "captcha", "slideverify"]
        let rejected = ["需要", "请", "失败", "未通过", "无效", "未完成", "为空", "不能为空", "缺少", "未验证", "required", "missing", "invalid", "failed", "empty"]
        return names.contains(where: message.contains) && rejected.contains(where: message.contains)
    }
    private static func isRateLimited(_ failure: PasswordLoginFailure) -> Bool {
        if failure.httpStatus == 429 || failure.businessCode == "429" { return true }
        let message = failure.serverMessage.lowercased()
        return ["频繁", "次数过多", "次数上限", "发送上限", "too many", "rate limit"].contains(where: message.contains)
    }

    public static func outcome(for error: Error) -> Outcome {
        if let error = error as? QQLoginError { return error.code == "429" ? .rateLimited : .rejected }
        if let failure = error as? PasswordLoginFailure {
            if isRateLimited(failure) { return .rateLimited }
            return failure.httpStatus < 500 ? .rejected : .uncertain
        }
        if case ZhiyunError.service(let code, _) = error {
            return code == "0830" ? .rateLimited : .rejected
        }
        if case CheryError.http(429) = error { return .rateLimited }
        if case CheryError.business(let code) = error {
            return code == "429" ? .rateLimited : .rejected
        }
        if case CheryError.invalidInput = error { return .rejected }
        return .uncertain
    }

    public static let rateLimitHint = "服务端限制了验证码获取，请停止重复点击并稍后手动重试。倒计时仅用于防止连续请求，结束不代表服务端限制已解除。"
}
