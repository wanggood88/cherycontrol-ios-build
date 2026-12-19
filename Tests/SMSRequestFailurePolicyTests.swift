import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class SMSRequestFailurePolicyTests: XCTestCase {
    func testZhiyunRateLimitKeepsGuardRegardlessOfMessage() {
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: ZhiyunError.service(code: "0830", message: "获取过于频繁，请稍后再试")), .rateLimited)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: ZhiyunError.service(code: "0830", message: "")), .rateLimited)
        XCTAssertTrue(SMSRequestFailurePolicy.rateLimitHint.contains("结束不代表"))
    }
    func testOtherDefinitiveFailuresAndUnknownTransmissionRemainDistinct() {
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: ZhiyunError.service(code: "0843", message: "设备验证")), .rejected)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: CheryError.invalidInput), .rejected)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: CheryError.http(429)), .rateLimited)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: CheryError.business("429")), .rateLimited)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: CheryError.transport), .uncertain)
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: URLError(.timedOut)), .uncertain)
    }
}

extension SMSRequestFailurePolicyTests {
    func failure(_ message: String, http: Int = 400, code: String = "5001", stage: PasswordLoginFailure.Stage = .smsRequest) -> PasswordLoginFailure {
        .init(stage: stage, httpStatus: http, businessCode: code, serverMessage: message)
    }
    func testOnlyExplicitSliderRejectionRequestsVerification() {
        for message in ["请先完成滑块验证", "滑块验证失败", "图形验证码不能为空", "需要人机验证", "captcha required", "slideVerifyParam missing"] {
            XCTAssertTrue(SMSRequestFailurePolicy.requiresSlider(for: failure(message)), message)
        }
        XCTAssertTrue(SMSRequestFailurePolicy.requiresSlider(for: failure("滑块校验未通过", http: 200)))
    }
    func testObservedSlidingVerificationRejectionOpensChallenge() {
        let observed = failure("滑动验证失败", http: 200, code: "400")
        XCTAssertTrue(SMSRequestFailurePolicy.requiresSlider(for: observed))
        XCTAssertTrue(SMSRequestFailurePolicy.requiresSlider(for: failure("请完成滑动校验", http: 200, code: "400")))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure("滑动验证请求过于频繁", http: 200, code: "400")))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure("滑动验证失败", http: 500, code: "400")))
    }
    func testGenericErrorsAndUncertainSendsNeverRequestSlider() {
        for message in ["", "请求参数格式不正确", "验证码错误", "安全验证服务异常", "滑块验证服务不可用"] {
            XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure(message)), message)
        }
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure("请先完成滑块验证", http: 500)))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure("请先完成滑块验证", stage: .smsLogin)))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: CheryError.http(400)))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: CheryError.business("5001")))
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: URLError(.timedOut)))
    }
    func testRateLimitTakesPriorityOverCaptchaWords() {
        let error = failure("滑块验证请求过于频繁，请稍后再试")
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: error))
        XCTAssertEqual(SMSRequestFailurePolicy.outcome(for: error), .rateLimited)
        XCTAssertFalse(SMSRequestFailurePolicy.requiresSlider(for: failure("captcha required", http: 429)))
    }
}
