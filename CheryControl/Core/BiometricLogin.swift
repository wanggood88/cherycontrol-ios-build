import Foundation
#if os(iOS)
import LocalAuthentication
#endif

/// 面容 ID 登录保存的本机账号凭据。仅在用户主动开启后写入本机钥匙串；
/// 用于账号在别处登录把本机顶下线、或主动退出后，在登录页经面容验证重新执行密码登录。
public struct BiometricCredential: Codable, Equatable, Sendable {
    public let provider: String
    public let phone: String
    public let password: String

    public init(provider: String, phone: String, password: String) {
        self.provider = provider
        self.phone = phone
        self.password = password
    }

    public var maskedPhone: String { Self.masked(phone) }

    public static func masked(_ phone: String) -> String {
        guard phone.count == 11 else { return phone }
        return String(phone.prefix(3)) + "****" + String(phone.suffix(4))
    }
}

enum BiometricLoginError: LocalizedError {
    case unavailable(String)
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .cancelled: return "已取消身份验证。"
        case .failed(let message): return message
        }
    }
}

#if os(iOS)
enum BiometricLogin {
    static let enabledKey = "chery.biometricLoginEnabled"

    struct Availability {
        let available: Bool
        let biometryType: LABiometryType
        let message: String

        var name: String {
            switch biometryType {
            case .faceID: return "面容 ID"
            case .touchID: return "触控 ID"
            default: return "面容 ID"
            }
        }
    }

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static func availability() -> Availability {
        let context = LAContext()
        var error: NSError?
        let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let type = context.biometryType
        let name: String
        switch type {
        case .faceID: name = "面容 ID"
        case .touchID: name = "触控 ID"
        default: name = "面容 ID"
        }
        if available {
            return Availability(available: true, biometryType: type, message: "可使用\(name)")
        }
        return Availability(available: false, biometryType: type, message: failureMessage(error, name: name))
    }

    static func loadCredential() -> BiometricCredential? {
        try? KeychainStore.loadBiometricCredential()
    }

    @discardableResult
    static func saveCredential(_ credential: BiometricCredential) throws -> BiometricCredential {
        try KeychainStore.saveBiometricCredential(credential)
        return credential
    }

    static func clearCredential() {
        try? KeychainStore.clearBiometricCredential()
    }

    /// 开启面容登录时的验证：必须使用已录入的生物识别。
    static func verify(reason: String) async throws {
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            let name = context.biometryType == .touchID ? "触控 ID" : "面容 ID"
            throw BiometricLoginError.unavailable(failureMessage(error, name: name))
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
            guard success else { throw BiometricLoginError.failed("身份验证未通过，请重试。") }
        } catch let error as LAError {
            throw mapped(error)
        }
    }

    /// 面容 ID 验证：优先生物识别，不可用或识别失败时允许使用设备密码兜底。
    static func authenticate(reason: String) async throws {
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = "使用设备密码"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            let name = context.biometryType == .touchID ? "触控 ID" : "面容 ID"
            throw BiometricLoginError.unavailable(failureMessage(error, name: name))
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: reason)
            guard success else { throw BiometricLoginError.failed("身份验证未通过，请重试。") }
        } catch let error as LAError {
            throw mapped(error)
        }
    }

    private static func mapped(_ error: LAError) -> BiometricLoginError {
        switch error.code {
        case .userCancel, .appCancel, .systemCancel, .userFallback:
            return .cancelled
        case .biometryNotAvailable:
            return .unavailable("当前设备不支持面容 ID。")
        case .biometryNotEnrolled:
            return .unavailable("尚未录入面容 ID，请先在系统设置中录入。")
        case .biometryLockout:
            return .unavailable("面容 ID 已暂时锁定，请先用设备密码解锁手机后再试。")
        case .passcodeNotSet:
            return .unavailable("请先在系统设置中设置设备密码。")
        default:
            return .failed(error.localizedDescription.isEmpty ? "身份验证失败，请重试。" : error.localizedDescription)
        }
    }

    private static func failureMessage(_ error: NSError?, name: String) -> String {
        guard let laError = error as? LAError else {
            return "当前设备不支持\(name)或尚未设置设备密码。"
        }
        switch laError.code {
        case .biometryNotAvailable:
            return "当前设备不支持\(name)。"
        case .biometryNotEnrolled:
            return "尚未录入\(name)，请先在系统设置中录入。"
        case .biometryLockout:
            return "\(name)已暂时锁定，请先用设备密码解锁手机后再试。"
        case .passcodeNotSet:
            return "请先在系统设置中设置设备密码。"
        default:
            return "\(name)暂不可用，请先在系统设置中检查。"
        }
    }
}
#else
enum BiometricLogin {
    static let enabledKey = "chery.biometricLoginEnabled"
    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
    static func loadCredential() -> BiometricCredential? { nil }
    @discardableResult
    static func saveCredential(_ credential: BiometricCredential) throws -> BiometricCredential { credential }
    static func clearCredential() {}
}
#endif
