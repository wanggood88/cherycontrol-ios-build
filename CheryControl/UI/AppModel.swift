import CheryVehicleSDK
import CoreLocation
import SwiftUI

enum CommandBannerState: Equatable {
    case idle
    case working(String)
    case success(String)
    case failure(String)
    case pending(CommandTicket, String)
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    @Published var loggedIn = false { didSet { publishWidgets() } }
    @Published var isDemo = false
    @Published private(set) var isBusy = false {
        didSet { if !isBusy { scheduleAutomaticRefresh() } }
    }
    @Published var vehicles: [Vehicle] = [] { didSet { publishWidgets() } }
    @Published var selected: Vehicle?
    @Published private var vehiclePermissions: [String: VehiclePermissionProfile] = [:]
    func permissions(for car: Vehicle) -> VehiclePermissionProfile {
        guard loggedIn, !isDemo else { return .init() }
        return vehiclePermissions[provider.rawValue + ":" + car.controlID] ?? .init()
    }
    private func refreshPermissions(for car: Vehicle) async {
        guard !isDemo, let service else { return }
        let identity = provider.rawValue + ":" + car.controlID
        let body = try? await service.readData("permissions", parameters: [:], vin: car.vin)
        guard loggedIn, identity == provider.rawValue + ":" + (selected?.controlID ?? "") else { return }
        vehiclePermissions[identity] = body.map { VehiclePermissionProfile(body: $0, vehicle: car) } ?? .init()
    }
    @Published var snapshot: VehicleSnapshot = .empty { didSet { publishWidgets() } }
    @Published private(set) var qqImageBase64: String?
    private var qqImagePhone: String?
    @Published private(set) var pendingSMSChallenge: CherySliderRequest?
    @Published private(set) var isRequestingSMS = false
    @Published private(set) var smsHint: String?
    @Published private(set) var smsCooldownUntil = UserDefaults.standard.object(forKey: "chery.smsCooldownUntil") as? Date
    @Published private(set) var locationError: String?
    @Published var airTemperature = 24
    @Published var airMinutes = 10
    @Published var activeAction: VehicleAction?
    @Published var banner: CommandBannerState = .idle {
        didSet {
            switch banner {
            case .failure: scheduleBannerDismiss(after: 8)
            case .success: scheduleBannerDismiss(after: 3)
            default: break
            }
        }
    }
    @Published private(set) var cloudProbeProgress: String?
    @Published var alertMessage: String?
    @Published var biometricLoginEnabled = false
    @Published private(set) var biometricBusy = false
    @Published var biometricError: String?
    @Published private(set) var biometricName: String = "面容 ID"
    @Published private(set) var biometricCredential: BiometricCredential?
    @Published var biometricPasswordPrompt = false
    @Published private(set) var biometricSetupPhone: String?
    /// 被顶下线 / 会话失效时，直接在提示框里提供「面容 ID 登录」按钮。
    @Published var biometricReloginPrompt = false
    @Published private(set) var pendingTicket: CommandTicket?
    @Published var confirmAllActions: Bool {
        didSet { UserDefaults.standard.set(confirmAllActions, forKey: "chery.confirmAllActions") }
    }
    @Published private(set) var provider: VehicleProvider = .chery
    @Published private(set) var deviceVerificationRequired = false
    @Published private(set) var checkinLoading = false
    @Published private(set) var checkinPoints: String?
    @Published private(set) var checkinDisplayName: String?
    @Published private(set) var checkinMessage: String?
    @Published private(set) var checkinSucceeded = false
    private var service: (any VehicleServing)?
    private var demoSnapshots: [String: VehicleSnapshot] = [:]
    private var temperatures: [String: Int] = [:]
    private var durations: [String: Int] = [:]
    private var refreshDepth = 0
    private var lastRefreshFinished: ContinuousClock.Instant?
    private var automaticRefreshRequested = false
    private var automaticRefreshTask: Task<Void, Never>?
    private var initializationTask: Task<Void, Never>?

    init() {
        confirmAllActions = UserDefaults.standard.bool(forKey: "chery.confirmAllActions")
        provider = VehicleProvider(rawValue: UserDefaults.standard.string(forKey: "chery.activeProvider") ?? "") ?? .chery
        biometricName = BiometricLogin.availability().name
        if BiometricLogin.isEnabled, let credential = BiometricLogin.loadCredential() {
            biometricCredential = credential
            biometricLoginEnabled = true
        } else if BiometricLogin.isEnabled {
            // 旧版本只保存了“启动锁屏”开关而没有登录凭据，升级后重置，等待重新开启。
            BiometricLogin.isEnabled = false
        }
        #if DEBUG
        // UI-only login preview: no credential restoration or vehicle requests.
        if ProcessInfo.processInfo.arguments.contains("--preview-login") {
            do {
                if provider == .chery {
                    let fixture = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--preview-sms-") }
                    service = try VehicleService(config: .bundled(), transport: fixture.map { LoginPreviewSMSTransport(mode: $0) as any HTTPTransport } ?? DiagnosticNetworkTransport(), store: LoginPreviewCredentialStore())
                } else { service = try Self.makeService(provider) }
            } catch { alertMessage = ErrorFormatter.message(for: error) }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            enterDemo()
            if ProcessInfo.processInfo.arguments.contains("--simulate-command-failure") {
                let result = CommandResult("failed", "1", reasons: [.object(["code": .string("11")])], message: "车门未上锁，无法远控")
                banner = .failure("启动发动机失败 · 7890\n" + CommandFailureDescription.message(for: result))
            }
            if ProcessInfo.processInfo.arguments.contains("--simulate-session-expiry") {
                Task { _ = await handleSessionExpiry(SessionExpiredError()) }
            }
            return
        }
        #endif
        do { service = try Self.makeService(provider) }
        catch { alertMessage = ErrorFormatter.message(for: error) }
        guard let service else { return }
        isBusy = true
        initializationTask = Task {
            defer { isBusy = false }
            do {
                loggedIn = try await service.restore()
                await restorePendingBanner()
                if loggedIn { await loadVehiclesAndState() }
                #if DEBUG
                if loggedIn, ProcessInfo.processInfo.arguments.contains("--inspect-platform-credentials") {
                    let fields = try await service.inspectPlatformCredentials()
                    let report: [String: Any] = ["credential_fields_present": fields,
                        "platforms": vehicles.map { ["vin_suffix": $0.shortVIN, "platform": $0.platform] }]
                    let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
                    let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("platform-diagnostic.json")
                    try data.write(to: url, options: .atomic)
                }
                #endif
            } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
        }
    }

    // App Intents and the UI share this model/service, busy guard and durable journal.
    private func shortcutOperation<T>(_ work: (any VehicleServing) async throws -> T) async throws -> T {
        await initializationTask?.value
        guard loggedIn, !isDemo, let service else { throw VehicleShortcutError("请先打开奇瑞车控并登录真实账号。") }
        guard !isBusy else { throw VehicleShortcutError("App 正在处理其他操作，请稍后再试。") }
        isBusy = true
        defer { isBusy = false }
        do { return try await work(service) }
        catch {
            _ = await handleSessionExpiry(error)
            throw VehicleShortcutError(ErrorFormatter.message(for: error))
        }
    }

    func shortcutVehicles() async throws -> [Vehicle] {
        try await shortcutOperation { service in
            let cars = try await service.vehicles()
            vehicles = cars
            return cars.filter { $0.supportsRemoteControl }
        }
    }
    func shortcutState(id: String) async throws -> (Vehicle, VehicleSnapshot) {
        try await shortcutOperation { service in
            let cars = try await service.vehicles()
            vehicles = cars
            let car = try VehicleShortcutPolicy.vehicle(id: id, from: cars)
            let state = try await service.state(vin: car.vin)
            #if !WIDGETS_DISABLED
            WidgetBridge.snapshot(state, car: car)
            #endif
            if selected?.vin == car.vin { snapshot = state }
            DiagnosticLog.shared.record("shortcut.state", ["vin": car.vin])
            return (car, state)
        }
    }
    func shortcutControl(id: String, action: VehicleAction, temperature: Int, minutes: Int) async throws -> String {
        try VehicleShortcutPolicy.validate(temperature: temperature, minutes: minutes)
        return try await shortcutOperation { service in
            let car = try VehicleShortcutPolicy.vehicle(id: id, from: await service.vehicles())
            pendingTicket = await service.pendingCommand()
            guard pendingTicket == nil else { throw VehicleShortcutError("存在未确认指令，请先查询原回执，勿重复发送。") }
            DiagnosticLog.shared.record("shortcut.command", ["action": action.rawValue, "vin": car.vin, "temperature": temperature, "minutes": minutes])
            do {
                let ticket = try await service.submit(action, vin: car.vin, airTemp: temperature, airMinutes: minutes)
                pendingTicket = await service.pendingCommand()
                let text = "\(action.title)已受理，VIN 尾号 \(car.shortVIN)。尚未确认执行结果，请使用“查询车控回执”或进入 App 查询，勿重复发送。" + (car.isSTSP && [.airOn, .engineStart].contains(action) ? "STSP 不设置运行时长，请自行确认关闭。" : "")
                banner = .pending(ticket, text)
                return text
            } catch {
                pendingTicket = await service.pendingCommand()
                if let ticket = pendingTicket { banner = .pending(ticket, "快捷指令发送结果未确认，请查询原回执，勿重复发送。") }
                throw error
            }
        }
    }
    func shortcutReceipt(expectedVIN: String? = nil, wait: Bool = false) async throws -> String {
        try await shortcutOperation { service in
            guard let ticket = await service.pendingCommand() else { return "当前没有待确认的车控指令。" }
            if let expectedVIN {
                let car = try VehicleShortcutPolicy.vehicle(id: expectedVIN, from: await service.vehicles())
                guard ticket.vin == car.vin else { throw VehicleShortcutError("另一辆车有待确认指令，请在 App 中查询。") }
            }
            DiagnosticLog.shared.record("shortcut.receipt", ["vin": ticket.vin, "seq": ticket.seq])
            let result = try await service.result(wait: wait, timeout: 15, interval: 3)
            pendingTicket = await service.pendingCommand()
            let prefix = "VIN 尾号 \(ticket.vin.suffix(4))，\(Self.actionTitle(ticket.action))"
            switch result.status {
            case "success":
                let text = prefix + "已执行成功。"; banner = .success(text); scheduleBannerDismiss(); return text
            case "failed":
                let text = prefix + "失败：" + CommandFailureDescription.message(for: result)
                banner = .failure(text); throw VehicleShortcutError(text)
            default:
                let text = prefix + "结果仍待确认，请稍后查询，勿重复发送。" + result.message
                banner = .pending(ticket, text); return text
            }
        }
    }
    // Watch receipts bind to the original journal sequence, never the latest UI banner.
    func watchReceipt(id: String, sequence: String) async throws -> (String, String) {
        try await shortcutOperation { service in
            let car = try VehicleShortcutPolicy.vehicle(id: id, from: await service.vehicles())
            guard let ticket = await service.pendingCommand(), !sequence.isEmpty,
                  ticket.seq == sequence, ticket.vin == car.vin else {
                throw VehicleShortcutError("原指令已在手机处理，或回执不匹配。请在手机核实结果。")
            }
            let result = try await service.result(wait: false, timeout: 15, interval: 3)
            pendingTicket = await service.pendingCommand()
            switch result.status {
            case "success":
                let text = "原指令已执行成功 · " + car.shortVIN
                banner = .success(text); scheduleBannerDismiss(); return ("success", text)
            case "failed":
                let text = "原指令执行失败：" + CommandFailureDescription.message(for: result)
                banner = .failure(text); return ("failure", text)
            default:
                let text = "原指令结果待确认，请稍后查询，勿重复发送。"
                banner = .pending(ticket, text); return ("pending", text)
            }
        }
    }
    func shortcutLocation(id: String) async throws -> VehicleCoordinate {
        try await shortcutOperation { service in
            let car = try VehicleShortcutPolicy.vehicle(id: id, from: await service.vehicles())
            DiagnosticLog.shared.record("shortcut.location", ["vin": car.vin])
            return try await service.location(vin: car.vin)
        }
    }

    func setVehicleAlias(_ alias: String, vin: String) {
        guard vehicles.contains(where: { $0.vin == vin }) else { return }
        objectWillChange.send()
        VehicleAliases().set(alias, vin: vin)
        publishWidgets()
    }

    // MARK: - 面容 ID 登录（账号密码登录凭据 + 本机生物验证）

    /// 面容 ID 登录仅支持奇瑞汽车 App 账号密码通道（凭据可重放登录）。
    var biometricChannelSupported: Bool {
        provider == .chery && !UserDefaults.standard.bool(forKey: "chery.miniProgramLogin")
    }

    /// 登录页是否展示「面容 ID 登录」按钮。
    var biometricLoginAvailable: Bool {
        biometricLoginEnabled && biometricChannelSupported && biometricCredential?.provider == provider.rawValue
    }

    /// 当前提示框是否应提供「面容 ID 登录」快捷按钮。
    var showsBiometricReloginPrompt: Bool {
        biometricReloginPrompt && biometricLoginAvailable
    }

    func dismissAlert() {
        alertMessage = nil
        biometricReloginPrompt = false
    }

    /// 在登录失效提示框里直接点「使用面容 ID 登录」。
    func reloginWithBiometricsFromPrompt() {
        dismissAlert()
        Task { await loginWithBiometrics() }
    }

    /// 已保存凭据的手机号（仅在可用时暴露给登录页）。
    var biometricSavedPhone: String? {
        biometricLoginAvailable ? biometricCredential?.phone : nil
    }

    /// 当前登录账号是否可配置面容 ID 登录。
    var supportsBiometricLogin: Bool {
        loggedIn && !isDemo && biometricChannelSupported
    }

    /// 开启或关闭面容登录。开启时先验证面容，再要求输入当前账号密码以验证并保存凭据。
    func setBiometricLogin(_ enabled: Bool) async {
        guard !biometricBusy, !isBusy, enabled != biometricLoginEnabled else { return }
        biometricError = nil
        if !enabled {
            guard biometricLoginEnabled else { return }
            biometricBusy = true; defer { biometricBusy = false }
            do {
                try await BiometricLogin.authenticate(reason: "验证身份以关闭\(biometricName)登录")
                clearBiometricCredential()
                biometricPasswordPrompt = false
                biometricSetupPhone = nil
            } catch let error as BiometricLoginError {
                if case .cancelled = error { biometricError = nil } else { biometricError = error.localizedDescription }
            } catch {
                biometricError = error.localizedDescription
            }
            return
        }
        guard loggedIn, !isDemo else {
            biometricError = "请先登录奇瑞汽车 App 账号，再开启\(biometricName)登录。"
            return
        }
        guard biometricChannelSupported else {
            biometricError = "\(biometricName)登录仅支持「奇瑞汽车」App 账号密码登录通道。"
            return
        }
        let availability = BiometricLogin.availability()
        biometricName = availability.name
        guard availability.available else {
            biometricError = availability.message
            return
        }
        guard let phone = (try? KeychainStore.loadActiveCherySession())?.phone, !phone.isEmpty else {
            biometricError = "未读取到当前账号，请退出后重新登录再开启。"
            return
        }
        biometricBusy = true; defer { biometricBusy = false }
        do {
            try await BiometricLogin.verify(reason: "验证\(biometricName)以开启\(biometricName)登录")
        } catch let error as BiometricLoginError {
            if case .cancelled = error { biometricError = nil } else { biometricError = error.localizedDescription }
            return
        } catch {
            biometricError = error.localizedDescription
            return
        }
        if let saved = biometricCredential, saved.provider == provider.rawValue, saved.phone == phone {
            BiometricLogin.isEnabled = true
            biometricLoginEnabled = true
            return
        }
        biometricSetupPhone = phone
        biometricPasswordPrompt = true
    }

    /// 在开启面容登录的弹窗中输入当前账号密码：先校验登录，成功后再保存凭据并正式开启。
    func completeBiometricSetup(password: String) async {
        guard biometricPasswordPrompt, !biometricBusy, !isBusy,
              let phone = biometricSetupPhone, let service else { return }
        guard !password.isEmpty else {
            biometricError = "请输入当前账号密码。"
            return
        }
        biometricError = nil
        biometricBusy = true; isBusy = true
        defer { biometricBusy = false; isBusy = false }
        do {
            try await service.login(phone: phone, password: password)
            let credential = BiometricCredential(provider: provider.rawValue, phone: phone, password: password)
            try BiometricLogin.saveCredential(credential)
            BiometricLogin.isEnabled = true
            biometricCredential = credential
            biometricLoginEnabled = true
            biometricPasswordPrompt = false
            biometricSetupPhone = nil
        } catch {
            biometricError = ErrorFormatter.message(for: error)
        }
    }

    func cancelBiometricSetup() {
        guard !biometricBusy else { return }
        biometricPasswordPrompt = false
        biometricSetupPhone = nil
        biometricError = nil
    }

    /// 登录页使用面容 ID 验证后，重放已保存的账号密码登录（用于被顶下线 / 退出后重新登录）。
    func loginWithBiometrics() async {
        guard biometricLoginAvailable, let credential = biometricCredential,
              !biometricBusy, !isBusy, !loggedIn, let service else { return }
        biometricError = nil
        biometricBusy = true
        defer { biometricBusy = false }
        do {
            try await BiometricLogin.authenticate(reason: "验证\(biometricName)以登录奇控")
        } catch let error as BiometricLoginError {
            if case .cancelled = error { biometricError = nil } else { biometricError = error.localizedDescription }
            return
        } catch {
            biometricError = error.localizedDescription
            return
        }
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await service.login(phone: credential.phone, password: credential.password)
            isDemo = false; loggedIn = true
            biometricError = nil; biometricReloginPrompt = false
            selected = nil; snapshot = .empty; smsHint = nil
            await restorePendingBanner()
            await loadVehiclesAndState()
        } catch {
            if await handleSessionExpiry(error) { return }
            biometricError = "\(biometricName)验证通过，但自动登录失败：" + ErrorFormatter.message(for: error)
        }
    }

    /// 切换账号或关闭时清除已保存的面容登录凭据，避免用面容登录到旧账号。
    private func clearBiometricCredential() {
        BiometricLogin.isEnabled = false
        BiometricLogin.clearCredential()
        biometricCredential = nil
        biometricLoginEnabled = false
    }

    func resyncWidgets() async {
        await refresh()
        publishWidgets()
    }

    private func publishWidgets() {
        WatchPhoneBridge.shared.publish(model: self)
        HomeQuickActionCoordinator.shared.synchronize(model: self)
        #if !WIDGETS_DISABLED
        WidgetBridge.publish(vehicles: vehicles, selected: selected, snapshot: snapshot, loggedIn: loggedIn && !isDemo)
        #endif
    }

    private static func makeService(_ provider: VehicleProvider) throws -> any VehicleServing {
        switch provider {
        case .chery: return try VehicleService(config: .bundled())
        case .zhiyun: return try ZhiyunVehicleService()
        case .jetour: return try JetourVehicleService()
        case .qq: return try VehicleService(config: .bundled(), store: SecureQQStore(), qqMode: true)
        }
    }
    func switchCheryLoginChannel(_ mini: Bool) async {
        await initializationTask?.value
        guard provider == .chery, !isBusy, !loggedIn else { return }
        guard pendingTicket == nil else { alertMessage = "请先处理未确认指令，再切换登录通道。"; return }
        let old = UserDefaults.standard.bool(forKey: "chery.miniProgramLogin")
        cancelSMSChallenge()
        UserDefaults.standard.set(mini, forKey: "chery.miniProgramLogin")
        do { service = try Self.makeService(.chery); smsHint = nil; objectWillChange.send() }
        catch { UserDefaults.standard.set(old, forKey: "chery.miniProgramLogin"); alertMessage = ErrorFormatter.message(for: error) }
    }

    func switchProvider(_ next: VehicleProvider) async {
        await initializationTask?.value
        guard next != provider, !isBusy else { return }
        guard pendingTicket == nil else { alertMessage = "有未确认指令，请先查询或核实车辆后处理旧记录，再切换服务。"; return }
        isBusy = true; defer { isBusy = false }
        do {
            let nextService = try Self.makeService(next)
            automaticRefreshTask?.cancel(); automaticRefreshTask = nil; automaticRefreshRequested = false
            cancelSMSChallenge()
            service = nextService; provider = next
            UserDefaults.standard.set(next.rawValue, forKey: "chery.activeProvider")
            loggedIn = false; isDemo = false; biometricError = nil
            biometricPasswordPrompt = false; biometricSetupPhone = nil
            vehicles = []; selected = nil; snapshot = .empty
            banner = .idle; deviceVerificationRequired = false; smsHint = nil; qqImageBase64 = nil; qqImagePhone = nil
            temperatures = [:]; durations = [:]; airTemperature = 24; airMinutes = 10
            resetCheckinState()
            loggedIn = try await nextService.restore()
            await restorePendingBanner()
            if loggedIn { await loadVehiclesAndState() }
        } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
    }

    func login(phone: String, password: String) async {
        DiagnosticLog.shared.record("user.login", ["method": "password"])
        guard !isBusy, let service else { return }
        guard phone.range(of: "^[0-9]{11}$", options: .regularExpression) != nil, !password.isEmpty else {
            alertMessage = "请输入 11 位手机号和账号密码"; return
        }
        isBusy = true; defer { isBusy = false }
        do {
            try await service.login(phone: phone, password: password)
            isDemo = false; loggedIn = true; biometricError = nil; biometricReloginPrompt = false
            if biometricLoginEnabled, biometricChannelSupported,
               let saved = try? BiometricLogin.saveCredential(
                    BiometricCredential(provider: provider.rawValue, phone: phone, password: password)) {
                biometricCredential = saved
            }
            selected = nil; snapshot = .empty
            await restorePendingBanner()
            await loadVehiclesAndState()
        } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
    }

    var smsCooldownSeconds: Int {
        guard let until = smsCooldownUntil else { return 0 }
        return min(60, max(0, Int(ceil(until.timeIntervalSinceNow))))
    }
    func clearSMSHint() { smsHint = nil }
    func resetSMSIdentity() { smsHint = nil; deviceVerificationRequired = false; qqImageBase64 = nil; qqImagePhone = nil }
    func requestQQImage(phone: String) async {
        guard provider == .qq, !isBusy, let service, phone.range(of: "^[0-9]{11}$", options: .regularExpression) != nil else { return }
        isBusy = true; defer { isBusy = false }
        qqImageBase64 = nil; qqImagePhone = nil
        do {
            let image = try await service.imageChallenge(phone: phone)
            guard image.utf8.count <= 3_000_000 else { throw CheryError.protocolError }
            var encoded = image.trimmingCharacters(in: .whitespacesAndNewlines)
            if encoded.lowercased().hasPrefix("data:image/"), let comma = encoded.firstIndex(of: ",") {
                encoded = String(encoded[encoded.index(after: comma)...])
            }
            encoded = encoded.components(separatedBy: .whitespacesAndNewlines).joined()
            guard let bytes = Data(base64Encoded: encoded), UIImage(data: bytes) != nil else {
                throw VehicleShortcutError("图片验证码返回成功，但图片格式无法识别，请重新获取或导出诊断日志。")
            }
            qqImageBase64 = encoded; qqImagePhone = phone
        } catch { alertMessage = ErrorFormatter.message(for: error) }
    }
    func addQQVehicle(vin: String) async {
        guard provider == .qq, loggedIn, !isBusy, pendingTicket == nil, let service else { return }
        isBusy = true; defer { isBusy = false }
        do {
            try await service.addManualVehicle(vin: vin)
            await loadVehiclesAndState()
        } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
    }
    private func setSMSCooldown(_ until: Date?) {
        smsCooldownUntil = until
        UserDefaults.standard.set(until, forKey: "chery.smsCooldownUntil")
    }
    func cancelSMSChallenge() {
        guard let request = pendingSMSChallenge else { return }
        request.session.cancel()
        pendingSMSChallenge = nil
        smsHint = "验证已取消，未发送短信。"
    }
    func completeSMSChallenge(_ request: CherySliderRequest, result: Result<SliderSession, Error>, currentPhone: String) async {
        guard pendingSMSChallenge?.id == request.id else { return }
        guard request.matches(id: request.id, phone: currentPhone, miniProgram: UserDefaults.standard.bool(forKey: "chery.miniProgramLogin"), provider: provider) else {
            cancelSMSChallenge(); smsHint = "登录信息已改变，请重新获取验证码。"; return
        }
        // Detach before awaiting the SMS request so duplicate callbacks cannot send twice.
        pendingSMSChallenge = nil
        switch result {
        case .success(let session):
            guard session === request.session, session.status == "verified" else {
                request.session.cancel(); smsHint = "验证已过期，请重新获取验证码。"; return
            }
            await sendSMSCode(phone: request.phone, imageCode: "", slider: session)
        case .failure(let error):
            request.session.cancel()
            if case SliderVerificationError.invalidState = error { smsHint = "验证已取消或过期，未发送短信。" }
            else { alertMessage = "滑块验证未完成，请重试。\n" + (error as NSError).localizedDescription }
        }
    }
    func requestSMSCode(phone: String, imageCode: String = "") async {
        guard !isBusy, smsCooldownSeconds == 0, pendingSMSChallenge == nil, service != nil else { return }
        guard phone.range(of: "^[0-9]{11}$", options: .regularExpression) != nil else { alertMessage = "请输入 11 位手机号"; return }
        await sendSMSCode(phone: phone, imageCode: imageCode, slider: nil)
    }
    private func sendSMSCode(phone: String, imageCode: String, slider: SliderSession?) async {
        guard !isBusy, smsCooldownSeconds == 0, let service else { slider?.cancel(); return }
        if provider == .qq && (qqImagePhone != phone || imageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            alertMessage = "请先获取图片并输入图片验证码。"; return
        }
        DiagnosticLog.shared.record("user.sms_request")
        isBusy = true; isRequestingSMS = true; smsHint = nil
        // Persist a global resend cooldown before the request: a timeout or restart may hide an accepted SMS.
        setSMSCooldown(Date().addingTimeInterval(60))
        defer { isRequestingSMS = false; isBusy = false }
        do {
            if provider == .chery, let slider {
                _ = try await service.sendSMSCode(phone: phone, slider: slider)
                smsHint = "验证码请求已受理，请查收短信。"
            } else if provider == .zhiyun && deviceVerificationRequired {
                try await service.sendDeviceCode(phone: phone)
                smsHint = "设备验证短信已请求，请输入设备验证码。"
            } else {
                _ = try await service.sendSMSCode(phone: phone, slideVerifyParam: provider == .qq ? .object(["imageCode": .string(imageCode)]) : .null)
                smsHint = "验证码请求已受理，请查收短信。"
            }
        } catch {
            if provider == .chery, slider == nil, SMSRequestFailurePolicy.requiresSlider(for: error) {
                // The first request was explicitly rejected, not accepted or timed out.
                // Permit exactly this user-initiated verification continuation; no retry loop.
                setSMSCooldown(nil)
                do {
                    pendingSMSChallenge = try CherySliderRequest(phone: phone, miniProgram: UserDefaults.standard.bool(forKey: "chery.miniProgramLogin"))
                    smsHint = "服务端要求安全验证，请完成滑块后获取短信。"
                } catch { alertMessage = "无法打开滑块验证，请重新获取验证码。" }
                return
            }
            if error is SliderVerificationError {
                setSMSCooldown(nil)
                smsHint = "滑块验证已失效，未发送短信，请重新获取验证码。"
                alertMessage = smsHint
                return
            }
            switch SMSRequestFailurePolicy.outcome(for: error) {
            case .rateLimited:
                // Start a full local guard at rejection; do not claim the server's limit expires then.
                setSMSCooldown(Date().addingTimeInterval(60))
                smsHint = SMSRequestFailurePolicy.rateLimitHint
                alertMessage = ErrorFormatter.message(for: error) + "\n" + SMSRequestFailurePolicy.rateLimitHint
            case .rejected:
                setSMSCooldown(nil)
                alertMessage = ErrorFormatter.message(for: error)
            case .uncertain:
                smsHint = "发送结果未确认，短信可能已发出，请查收并等待倒计时结束。"
                alertMessage = ErrorFormatter.message(for: error) + "\n短信不会自动重发。"
            }
        }
    }
    func loginSMS(phone: String, code: String) async {
        DiagnosticLog.shared.record("user.login", ["method": "sms"])
        guard !isBusy, let service else { return }
        guard phone.range(of: "^[0-9]{11}$", options: .regularExpression) != nil,
              code.utf16.count >= 4, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alertMessage = "请输入 11 位手机号和收到的短信验证码（至少 4 个字符）"; return
        }
        isBusy = true; defer { isBusy = false }
        do {
            if provider == .zhiyun && deviceVerificationRequired {
                try await service.verifyDevice(phone: phone, code: code)
                deviceVerificationRequired = false
                setSMSCooldown(nil)
                smsHint = "设备已验证。请重新获取登录验证码，旧登录码不可复用。"
                return
            }
            try await service.loginSMS(phone: phone, code: code)
            isDemo = false; loggedIn = true; biometricError = nil; biometricReloginPrompt = false
            if biometricLoginEnabled, let saved = biometricCredential, saved.phone != phone {
                // 换用另一账号通过短信登录时，清除旧账号的面容登录凭据，避免面容登录回旧账号。
                clearBiometricCredential()
            }
            selected = nil; snapshot = .empty; smsHint = nil; qqImageBase64 = nil; qqImagePhone = nil
            await restorePendingBanner()
            await loadVehiclesAndState()
        } catch {
            if case ZhiyunError.service(let code, _) = error, code == "0843" {
                deviceVerificationRequired = true; setSMSCooldown(nil)
                smsHint = "需要验证本机。请获取设备验证码并完成验证，然后重新获取登录码。"
            } else if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) }
        }
    }

    func enterDemo() {
        guard !isBusy else { return }
        isDemo = true; loggedIn = true; banner = .idle; biometricError = nil
        biometricReloginPrompt = false
        biometricPasswordPrompt = false; biometricSetupPhone = nil
        if provider == .qq {
            var qq1 = try! Vehicle(vin: "LVTDEMA1234567890", name: "QQ 冰淇淋演示", platform: "qq")
            qq1.powertrain = "electric"
            var qq2 = try! Vehicle(vin: "LVTDEMA1234567891", name: "小蚂蚁演示", platform: "qq")
            qq2.powertrain = "electric"
            vehicles = [qq1, qq2]
        } else {
            vehicles = [
                try! Vehicle(vin: "LVTDEMA1234567890", name: "瑞虎 8 PRO", platform: "0"),
                try! Vehicle(vin: "LVTDEMA1234567891", name: "探索 06", platform: "0")
            ]
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo-stsp") {
            vehicles[0] = try! Vehicle(.object(["vin": .string("LVTDEMA1234567890"), "vehicleName": .string("STSP 混动车型演示"), "platform": .number(2), "powerType": .number(2)]))
        }
        if ProcessInfo.processInfo.arguments.contains("--demo-pure-electric") {
            vehicles[0] = try! Vehicle(.object(["vin": .string("LVTDEMA1234567890"), "vehicleName": .string("纯电车型演示"), "platform": .number(0), "powerType": .number(1)]))
        }
        #endif
        selected = vehicles[0]
        snapshot = demoSnapshot(for: vehicles[0])
        airTemperature = temperatures[vehicles[0].vin] ?? 24
        airMinutes = durations[vehicles[0].vin] ?? 10
    }

    /// Lifecycle events only request a read; they never submit or replay controls.
    func requestAutomaticRefresh() {
        guard loggedIn else { return }
        // An in-flight read already covers a simultaneous appearance / foreground event.
        guard refreshDepth == 0 else { return }
        automaticRefreshRequested = true
        scheduleAutomaticRefresh()
    }

    private func scheduleAutomaticRefresh() {
        guard loggedIn, automaticRefreshRequested, !isBusy, automaticRefreshTask == nil else { return }
        automaticRefreshTask = Task { [weak self] in
            // A page appearance and scene activation commonly arrive in the same frame.
            try? await Task.sleep(for: .milliseconds(200))
            guard let self else { return }
            self.automaticRefreshTask = nil
            guard self.loggedIn else { self.automaticRefreshRequested = false; return }
            // Keep the request queued if a command or another SDK operation started meanwhile.
            guard !self.isBusy else { return }
            self.automaticRefreshRequested = false
            if let finished = self.lastRefreshFinished, finished.duration(to: .now) < .milliseconds(500) { return }
            await self.refresh()
        }
    }

    private func beginStateRefresh() { refreshDepth += 1 }
    private func endStateRefresh() {
        refreshDepth -= 1
        if refreshDepth == 0 {
            lastRefreshFinished = .now
            // This read also satisfies any lifecycle request queued during a preceding operation.
            automaticRefreshRequested = false
        }
    }

    func refresh() async {
        DiagnosticLog.shared.record("user.refresh", ["busy": isBusy, "logged_in": loggedIn])
        guard !isBusy else { return }
        beginStateRefresh()
        isBusy = true
        defer { endStateRefresh(); isBusy = false }
        if isDemo {
            try? await Task.sleep(for: .milliseconds(350))
            if let selected { snapshot = demoSnapshot(for: selected) }
        } else { await loadVehiclesAndState() }
    }

    // MARK: - 每日签到（仅奇瑞汽车 App 账号）

    /// 登录真实账号后总是显示签到卡片（不可用通道也会说明原因，便于发现该功能）。
    var showsDailyCheckinCard: Bool { loggedIn && !isDemo }

    var supportsDailyCheckin: Bool {
        provider == .chery && loggedIn && !isDemo && !UserDefaults.standard.bool(forKey: "chery.miniProgramLogin")
    }

    /// 签到卡片不可用时的说明；nil 表示当前通道可签到。
    var checkinUnavailableReason: String? {
        guard loggedIn, !isDemo else { return "请先登录奇瑞汽车 App 账号" }
        if provider != .chery {
            return "每日签到仅支持「奇瑞汽车」App 账号，当前为「\(provider.title)」通道。可切换到奇瑞汽车通道并重新登录后使用。"
        }
        if UserDefaults.standard.bool(forKey: "chery.miniProgramLogin") {
            return "当前为小程序登录通道，签到需要使用奇瑞汽车 App 账号登录通道。"
        }
        return nil
    }

    /// 读取奇瑞汽车 App 账号昵称与积分（“我的”页显示用）。
    func loadCheckinProfile() async {
        guard supportsDailyCheckin, !isBusy, let service else { return }
        isBusy = true; defer { isBusy = false }
        do {
            let data = try await service.accountDetails()
            guard provider == .chery, loggedIn, !isDemo else { return }
            checkinDisplayName = data["displayName"].text
            checkinPoints = data["pointAccount"]["payableBalance"].text
        } catch {
            // 读取积分失败不弹窗、不影响其它功能；登录态失效仍按全局规则处理。
            _ = await handleSessionExpiry(error)
        }
    }

    /// 执行奇瑞汽车 App 每日签到（SJ10002）。
    func performDailyCheckin() async {
        guard supportsDailyCheckin, !isBusy, !checkinLoading, let service else { return }
        isBusy = true; checkinLoading = true
        defer { checkinLoading = false; isBusy = false }
        checkinMessage = nil
        do {
            let response = try await service.dailySignIn()
            guard provider == .chery, loggedIn, !isDemo else { return }
            checkinSucceeded = true
            let text = response["message"].text.trimmingCharacters(in: .whitespacesAndNewlines)
            checkinMessage = text.isEmpty ? "签到成功" : text
            if let data = try? await service.accountDetails() {
                checkinDisplayName = data["displayName"].text
                checkinPoints = data["pointAccount"]["payableBalance"].text
            }
        } catch {
            checkinSucceeded = false
            if let chery = error as? CheryError, case .business(let reason) = chery {
                checkinMessage = "签到失败：" + reason
            } else {
                let expired = await handleSessionExpiry(error)
                if !expired { checkinMessage = "签到失败：" + ErrorFormatter.message(for: error) }
            }
        }
    }

    // MARK: - 创作者中心（奇瑞汽车 App 官方 H5）

    /// 登录真实账号后显示创作者中心入口卡片（不可用通道也会说明原因）。
    var showsCreatorCenterCard: Bool { loggedIn && !isDemo }

    var supportsCreatorCenter: Bool {
        provider == .chery && loggedIn && !isDemo && !UserDefaults.standard.bool(forKey: "chery.miniProgramLogin")
    }

    /// 创作者中心入口不可用时的说明；nil 表示可用。
    var creatorCenterUnavailableReason: String? {
        guard loggedIn, !isDemo else { return "请先登录奇瑞汽车 App 账号" }
        if provider != .chery {
            return "创作者中心仅支持「奇瑞汽车」App 账号，当前为「\(provider.title)」通道。可切换到奇瑞汽车通道并重新登录后使用。"
        }
        if UserDefaults.standard.bool(forKey: "chery.miniProgramLogin") {
            return "当前为小程序登录通道，创作者中心需要使用奇瑞汽车 App 账号登录通道。"
        }
        return nil
    }

    /// 读取供官方 H5 页面使用的 access_token；遇到车控操作占用时短暂排队重试。
    func creatorCenterAccessToken() async throws -> String {
        guard supportsCreatorCenter, let service else {
            throw VehicleShortcutError(creatorCenterUnavailableReason ?? "请先登录奇瑞汽车 App 账号。")
        }
        var lastBusy: Error?
        for _ in 0..<16 {
            do {
                return try await service.appWebAccessToken()
            } catch let error as CheryError {
                if case .busy = error {
                    lastBusy = error
                    try? await Task.sleep(for: .milliseconds(250))
                    continue
                }
                if await handleSessionExpiry(error) { throw VehicleShortcutError("登录已过期，请重新登录。") }
                throw VehicleShortcutError(ErrorFormatter.message(for: error))
            } catch {
                throw VehicleShortcutError(ErrorFormatter.message(for: error))
            }
        }
        _ = lastBusy
        throw VehicleShortcutError("App 正在处理其他操作，请稍后再试。")
    }

    /// 从云端拉取奇瑞汽车 App 的保养履历（维保结算记录）。
    func loadCloudMaintenance(for car: Vehicle) async throws -> (records: [MaintenanceRecord], total: Int) {
        guard let service else { throw VehicleShortcutError("请先登录奇瑞汽车账号。") }
        guard !isDemo else { throw VehicleShortcutError("演示模式不读取云端保养履历。") }
        guard provider == .chery else { throw VehicleShortcutError("保养履历仅支持奇瑞汽车账号，当前为「\(provider.title)」通道。") }
        guard !UserDefaults.standard.bool(forKey: "chery.miniProgramLogin") else {
            throw VehicleShortcutError("当前为小程序登录通道，保养履历需要使用奇瑞汽车 App 账号登录。")
        }
        guard !isBusy else { throw VehicleShortcutError("App 正在处理其他操作，请稍后再试。") }
        isBusy = true; defer { isBusy = false }
        var collected: [MaintenanceRecord] = []
        var seen = Set<String>()
        var total = 0
        do {
            var pageNo = 1
            while pageNo <= 20 {
                let data = try await service.maintenanceHistory(pageNo: pageNo, pageSize: 10)
                let page = CloudMaintenanceParser.parsePage(data, expectedVIN: car.vin)
                total = max(total, page.total)
                for record in page.records {
                    let key = record.remoteID ?? record.id.uuidString
                    if seen.insert(key).inserted { collected.append(record) }
                }
                if page.rawCount < 10 { break }
                if page.total > 0 && pageNo * 10 >= page.total { break }
                pageNo += 1
            }
            return (collected, max(total, collected.count))
        } catch let error as CheryError {
            switch error {
            case .business(let reason):
                throw VehicleShortcutError(reason.isEmpty ? "读取保养履历失败，请稍后重试。" : reason)
            case .unsupported:
                throw VehicleShortcutError("当前登录方式不支持读取保养履历，请使用奇瑞汽车 App 账号登录。")
            case .transport:
                throw VehicleShortcutError("网络连接失败，请检查网络后重试。")
            case .protocolError:
                throw VehicleShortcutError("云端返回的保养履历格式异常，请稍后重试。")
            default:
                throw VehicleShortcutError(ErrorFormatter.message(for: error))
            }
        } catch {
            if await handleSessionExpiry(error) { throw VehicleShortcutError("登录已过期，请重新登录。") }
            throw VehicleShortcutError(ErrorFormatter.message(for: error))
        }
    }

    private func resetCheckinState() {
        checkinPoints = nil; checkinDisplayName = nil; checkinMessage = nil; checkinSucceeded = false
    }

    /// The digital-key page needs a definite outcome for the vehicle-list read,
    /// independent of the selected vehicle's unrelated telemetry request.
    /// Uses the same busy/lifecycle gates as ordinary refreshes, so a foreground
    /// event cannot start a second account read while this one is in flight.
    func refreshVehicleListForDigitalKey() async -> VehicleListRefreshOutcome {
        guard !isBusy else { return .busy }
        guard loggedIn else { return .notLoggedIn }
        guard !isDemo else { return .demo }
        guard provider == .chery, service != nil else { return .unavailable }
        beginStateRefresh()
        isBusy = true
        defer { endStateRefresh(); isBusy = false }
        return await loadVehicleList(clearSnapshot: false)
    }

    func selectVehicle(_ car: Vehicle) {
        guard !isBusy, vehicles.contains(car) else { return }
        selected = car
        airTemperature = temperatures[car.vin] ?? (car.isQQ ? 25 : 24)
        airMinutes = durations[car.vin] ?? (car.isQQ ? 5 : 10)
        if isDemo { snapshot = demoSnapshot(for: car); banner = .idle; return }
        snapshot = .empty
        isBusy = true
        Task { defer { isBusy = false }; await refreshSelectedState() }
    }

    func perform(_ action: VehicleAction, airTemp: Int? = nil, airMinutes: Int? = nil) async {
        DiagnosticLog.shared.record("user.command", ["action": action.rawValue, "vin": selected?.vin ?? "", "demo": isDemo, "busy": isBusy, "pending": pendingTicket != nil, "air_temperature": airTemp ?? airTemperature, "air_minutes": airMinutes ?? self.airMinutes])
        guard !isBusy, let car = selected else { return }
        let temperature = car.isQQ ? 25 : (airTemp ?? airTemperature)
        let minutes = car.isQQ ? 5 : (airMinutes ?? self.airMinutes)
        guard (16...30).contains(temperature), (5...30).contains(minutes) else { alertMessage = "空调参数超出可选范围"; return }
        if isDemo { await performDemo(action, temperature: temperature, minutes: minutes, car: car); return }
        guard car.supportsRemoteControl else { alertMessage = "当前车辆平台暂不支持远程控制"; return }
        guard ControlLibrary.allows("basic:" + action.rawValue, vehicle: car) else { alertMessage = "当前车型不支持此项控制"; return }
        guard pendingTicket == nil else { alertMessage = "上一条指令结果尚未确认，请先查询原回执。"; return }
        guard let service else { return }
        isBusy = true; activeAction = action
        banner = .working("正在发送「\(action.title)」…")
        defer { isBusy = false; activeAction = nil }
        do {
            _ = try await service.submit(action, vin: car.vin, airTemp: temperature, airMinutes: minutes)
            pendingTicket = await service.pendingCommand()
            banner = .working("已受理，等待车辆最终回执…")
            let result = try await service.result(wait: true)
            pendingTicket = await service.pendingCommand()
            if result.status == "success" {
                if action == .airOn { rememberClimate(temperature: temperature, minutes: minutes, vin: car.vin) }
                banner = .success("\(action.title)成功 · \(car.shortVIN)")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                await refreshSelectedState()
                scheduleBannerDismiss()
            } else if result.status != "failed", let ticket = pendingTicket {
                banner = .pending(ticket, "\(action.title)仍需确认 · \(car.shortVIN)。" + result.message)
            } else {
                banner = .failure("\(action.title)失败 · \(car.shortVIN)\n" + CommandFailureDescription.message(for: result))
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        } catch {
            if await handleSessionExpiry(error) { return }
            pendingTicket = await service.pendingCommand()
            if let ticket = pendingTicket {
                banner = .pending(ticket, ticket.seq.isEmpty
                    ? "「\(Self.actionTitle(ticket.action))」提交结果未确认 · \(ticket.vin.suffix(4))。未取得回执编号，无法查询；请核实车辆状态后处理旧记录，勿重复发送。"
                    : "「\(Self.actionTitle(ticket.action))」结果未确认 · \(ticket.vin.suffix(4))，请查询原回执")
            } else { banner = .failure(ErrorFormatter.message(for: error)) }
        }
    }

    func readVehicleData(_ key: String, parameters: [String: JSON], expectedVehicleID: String) async throws -> JSON {
        guard !isBusy, let service, let car = selected, car.controlID == expectedVehicleID,
              VehicleDataLibrary.keys(for: car).contains(key), !isDemo else { throw CheryError.unsupported }
        isBusy = true; defer { isBusy = false }
        DiagnosticLog.shared.record("user.vehicle_data", ["kind": key, "vin": car.vin, "parameters": parameters])
        do { return try await service.readData(key, parameters: parameters, vin: car.vin) }
        catch { _ = await handleSessionExpiry(error); throw error }
    }

    /// 云端能力探测：读取权限清单并逐个拉取数据接口，只读、不发送车辆控制。
    func probeCloudCapabilities(for car: Vehicle) async throws -> CloudCapabilityReport {
        guard loggedIn, !isDemo else { throw VehicleShortcutError("请先登录真实车辆账号；演示模式无法访问云端。") }
        guard let service else { throw CheryError.unsupported }
        // 等待正在进行的刷新释放服务端操作队列。
        for _ in 0..<24 where isBusy {
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { throw CancellationError() }
        }
        guard !isBusy else { throw VehicleShortcutError("车辆正在刷新，请稍后再试。") }
        guard selected?.controlID == car.controlID else { throw VehicleShortcutError("请先切换到该车辆后再拉取。") }
        isBusy = true
        defer { cloudProbeProgress = nil; isBusy = false }

        let keys = VehicleDataLibrary.keys(for: car)
        let identity = provider.rawValue + ":" + car.controlID
        var permissionsJSON: JSON?
        var permissionsError: String?

        if keys.contains("permissions") {
            cloudProbeProgress = "正在读取车辆权限清单…"
            do {
                let body = try await service.readData("permissions", parameters: [:], vin: car.vin)
                permissionsJSON = body
                vehiclePermissions[identity] = VehiclePermissionProfile(body: body, vehicle: car)
            } catch let error as CheryError {
                if case .unsupported = error {
                    permissionsError = "当前通道不提供权限清单"
                } else {
                    if await handleSessionExpiry(error) { throw SessionExpiredError(credentialsCleared: true) }
                    permissionsError = ErrorFormatter.message(for: error)
                }
            } catch {
                if await handleSessionExpiry(error) { throw SessionExpiredError(credentialsCleared: true) }
                permissionsError = ErrorFormatter.message(for: error)
            }
        }
        if Task.isCancelled { throw CancellationError() }

        var fetches: [String: CloudDataFetch] = [:]
        for key in keys where key != "state" && key != "permissions" {
            cloudProbeProgress = "正在拉取「\(VehicleDataLibrary.titles[key] ?? key)」…"
            if Task.isCancelled { throw CancellationError() }
            do {
                let value = try await service.readData(key, parameters: [:], vin: car.vin)
                fetches[key] = CloudDataFetch(value: value)
            } catch let error as CheryError {
                if case .unsupported = error {
                    fetches[key] = CloudDataFetch(unsupported: true)
                } else {
                    if await handleSessionExpiry(error) { throw SessionExpiredError(credentialsCleared: true) }
                    fetches[key] = CloudDataFetch(message: ErrorFormatter.message(for: error))
                }
            } catch {
                if await handleSessionExpiry(error) { throw SessionExpiredError(credentialsCleared: true) }
                fetches[key] = CloudDataFetch(message: ErrorFormatter.message(for: error))
            }
        }
        if Task.isCancelled { throw CancellationError() }
        DiagnosticLog.shared.record("user.cloud_capability_probe", ["vin": car.vin, "data_keys": keys.count])
        return CloudCapabilityBuilder.build(car: car, keys: keys,
                                            permissions: permissionsJSON, permissionsError: permissionsError,
                                            fetches: fetches)
    }

    /// 历史行程查询：record=日期索引（NTSP/智云），day=单日行程，last/detail=最近一次行程回退。
    func loadTripData(_ kind: String, day: String?, expectedVehicleID: String) async throws -> JSON {
        guard let car = selected, car.controlID == expectedVehicleID else { throw CheryError.invalidInput }
        if isDemo { return .null }
        guard let service else { throw CheryError.unsupported }
        DiagnosticLog.shared.record("user.trip_history", ["kind": kind, "vin": car.vin])
        do {
            switch kind {
            case "record": return try await service.tripRecords(vin: car.vin)
            case "day": return try await service.oneDayTrips(day: day ?? "", vin: car.vin)
            case "last": return try await service.readData("driveLast", parameters: [:], vin: car.vin)
            case "detail": return try await service.readData("driveDetail", parameters: [:], vin: car.vin)
            default: throw CheryError.unsupported
            }
        } catch {
            _ = await handleSessionExpiry(error)
            throw error
        }
    }

    func prepareHomeQuickAction(_ entry: HomeQuickAction) async -> Vehicle? {
        await initializationTask?.value
        await automaticRefreshTask?.value
        guard !Task.isCancelled else { return nil }
        guard !isBusy, pendingTicket == nil else { alertMessage = "请先等待当前操作完成或处理未确认回执，再使用桌面操作。"; return nil }
        guard !isDemo else { alertMessage = "演示模式不能执行桌面控车操作。"; return nil }
        guard let provider = entry.provider, let action = entry.action else { alertMessage = "桌面操作配置已失效。"; return nil }
        if provider != self.provider { await switchProvider(provider) }
        guard loggedIn, let service, !isBusy else { alertMessage = "请先登录对应车辆服务，登录后重新点击桌面操作；不会自动补发。"; return nil }
        isBusy = true; beginStateRefresh()
        defer { endStateRefresh(); isBusy = false }
        do {
            try entry.validate()
            let cars = try await service.vehicles()
            guard !Task.isCancelled else { return nil }
            vehicles = cars
            let car = try VehicleShortcutPolicy.vehicle(id: entry.vehicleID, from: cars)
            guard ControlLibrary.allows("basic:" + action.rawValue, vehicle: car) else { throw VehicleShortcutError("当前车型不支持此项桌面操作。") }
            let state = try await service.state(vin: car.vin)
            guard !Task.isCancelled else { return nil }
            selected = car; snapshot = state
            DiagnosticLog.shared.record("home_quick_action.prepared", ["id": entry.id.uuidString, "action": action.rawValue, "vin": car.vin])
            return car
        } catch {
            if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) }
            return nil
        }
    }
    func executeHomeQuickAction(_ entry: HomeQuickAction, vehicleID: String) async {
        await automaticRefreshTask?.value
        guard !isBusy else { alertMessage = "App 正在处理其他操作，请完成后重新点击桌面操作。"; return }
        guard HomeQuickActionStore().resolve(type: entry.shortcutType) == entry,
              provider == entry.provider, selected?.controlID == vehicleID,
              vehicleID == entry.vehicleID, loggedIn, !isDemo, let action = entry.action else {
            alertMessage = "车辆、登录状态或桌面配置已变化，请重新点击桌面操作。"; return
        }
        DiagnosticLog.shared.record("home_quick_action.confirmed", ["id": entry.id.uuidString, "action": action.rawValue, "vin": entry.vehicleID])
        await perform(action, airTemp: entry.temperature, airMinutes: entry.minutes)
    }

    func performDIYControl(_ original: ConfiguredControl, confirmedAction: String, expectedVehicleID: String) async {
        guard !isBusy, let car = selected, car.controlID == expectedVehicleID else { return }
        do {
            let resolved = try ControlTileState.confirmed(original, snapshot: snapshot, expectedAction: confirmedAction)
            await performConfigured(resolved, expectedVehicleID: expectedVehicleID)
        } catch { alertMessage = ErrorFormatter.message(for: error) }
    }
    func performConfigured(_ control: ConfiguredControl, expectedVehicleID: String) async {
        guard !isBusy, let car = selected, car.controlID == expectedVehicleID else { return }
        do { try ControlLibrary.validate(control, vehicle: car) }
        catch {
            let text = ErrorFormatter.message(for: error)
            alertMessage = text
            // 同时写入失败横幅，组合指令才能据此中止后续步骤。
            banner = .failure("\(control.title)失败：\(text)")
            return
        }
        if let action = control.basicAction { await perform(action); return }
        guard !isDemo else { banner = .success("演示：已预览「\(control.title)」，未发送指令"); return }
        guard pendingTicket == nil, let service else { alertMessage = "请先处理上一条未确认指令。"; return }
        isBusy = true
        defer { isBusy = false }
        DiagnosticLog.shared.record("user.configured_command", ["action": control.action, "title": control.title, "vin": car.vin, "parameters": control.parameters])
        banner = .working("正在发送「\(control.title)」…")
        do {
            _ = try await service.submitConfigured(control, vin: car.vin)
            pendingTicket = await service.pendingCommand()
            banner = .working("已受理，等待车辆最终回执…")
            let result = try await service.result(wait: true)
            pendingTicket = await service.pendingCommand()
            if result.status == "success" {
                banner = .success("\(control.title)成功 · \(car.shortVIN)")
                await refreshSelectedState()
                scheduleBannerDismiss()
            } else if let ticket = pendingTicket {
                banner = .pending(ticket, "\(control.title)仍需确认。" + result.message)
            } else {
                banner = .failure("\(control.title)失败：" + CommandFailureDescription.message(for: result))
            }
        } catch {
            if await handleSessionExpiry(error) { return }
            pendingTicket = await service.pendingCommand()
            if let ticket = pendingTicket {
                banner = .pending(ticket, "「\(control.title)」结果未确认，请查询原回执；无回执编号时核实车辆实际状态，勿重复发送。")
            } else { banner = .failure(ErrorFormatter.message(for: error)) }
        }
    }

    func checkPendingReceipt() async {
        DiagnosticLog.shared.record("user.query_receipt", ["pending": pendingTicket != nil])
        guard !isDemo, let ticket = pendingTicket, !isBusy, let service else { return }
        isBusy = true; banner = .working("正在查询原指令回执 · \(ticket.vin.suffix(4))…")
        defer { isBusy = false }
        do {
            let result = try await service.result(wait: false)
            pendingTicket = await service.pendingCommand()
            switch result.status {
            case "success":
                banner = .success("\(Self.actionTitle(ticket.action))已执行成功 · \(ticket.vin.suffix(4))")
                if selected?.vin == ticket.vin { await refreshSelectedState() }
                scheduleBannerDismiss()
            case "failed": banner = .failure("\(Self.actionTitle(ticket.action))执行失败 · \(ticket.vin.suffix(4))\n" + CommandFailureDescription.message(for: result))
            default: banner = .pending(ticket, "未取得最终回执 · VIN 尾号 \(ticket.vin.suffix(4))。如已核实车辆状态，可处理旧记录")
            }
        } catch {
            if await handleSessionExpiry(error) { return }
            pendingTicket = await service.pendingCommand()
            banner = .pending(ticket, "回执未确认 · \(ticket.vin.suffix(4))：" + ErrorFormatter.message(for: error))
        }
    }

    func dismissPendingCommand() async {
        guard !isBusy, let ticket = pendingTicket, let service else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await service.dismissPendingCommand(expectedSequence: ticket.seq)
            pendingTicket = await service.pendingCommand()
            banner = .idle
        } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
    }

    func fetchLocation() async -> CLLocationCoordinate2D? {
        guard !isBusy, let car = selected else { return nil }
        if isDemo { return CLLocationCoordinate2D(latitude: 31.2155, longitude: 121.5510) }
        guard let service else { locationError = "车辆服务未就绪，请重试。"; return nil }
        locationError = nil
        isBusy = true; defer { isBusy = false }
        do {
            let coordinate = try await service.location(vin: car.vin)
            guard !Task.isCancelled, selected?.controlID == car.controlID else { return nil }
            return CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        } catch {
            guard !Task.isCancelled, selected?.controlID == car.controlID else { return nil }
            if !(await handleSessionExpiry(error)) { locationError = ErrorFormatter.message(for: error) }
            return nil
        }
    }

    func logout() {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                if !isDemo { try await service?.logout() }
                isDemo = false; loggedIn = false; biometricError = nil
                biometricPasswordPrompt = false; biometricSetupPhone = nil
                biometricReloginPrompt = false
                vehicles = []; selected = nil
                snapshot = .empty; banner = .idle
                resetCheckinState()
                // Pending commands remain securely stored and reappear after a real login.
            } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
        }
    }

    @discardableResult
    private func handleSessionExpiry(_ error: Error) async -> Bool {
        guard let expired = error as? SessionExpiredError else { return false }
        automaticRefreshTask?.cancel(); automaticRefreshTask = nil
        automaticRefreshRequested = false
        DiagnosticLog.shared.record("session.expired", ["credentials_cleared": expired.credentialsCleared])
        loggedIn = false; isDemo = false; biometricError = nil
        biometricPasswordPrompt = false; biometricSetupPhone = nil
        vehiclePermissions = [:]
        vehicles = []; selected = nil; snapshot = .empty
        temperatures = [:]; durations = [:]; activeAction = nil
        banner = .idle
        resetCheckinState()
        pendingTicket = await service?.pendingCommand()
        if biometricLoginAvailable {
            biometricReloginPrompt = true
            alertMessage = "账号可能已在其他设备登录，本机登录已被顶下线。点下方「使用\(biometricName)登录」即可快速重新登录。"
        } else {
            biometricReloginPrompt = false
            alertMessage = expired.localizedDescription
        }
        return true
    }

    private func restorePendingBanner() async {
        pendingTicket = await service?.pendingCommand()
        if let pendingTicket { banner = .pending(pendingTicket, "有未确认的「\(Self.actionTitle(pendingTicket.action))」指令 · \(pendingTicket.vin.suffix(4))") }
        else { banner = .idle }
    }
    private func loadVehiclesAndState() async {
        guard service != nil else { return }
        beginStateRefresh(); defer { endStateRefresh() }
        if case .success = await loadVehicleList() {
            await refreshSelectedState()
        }
    }

    /// Shared list handling preserves current selection and the existing empty
    /// list/session-expiry behavior without hiding its result from callers.
    private func loadVehicleList(clearSnapshot: Bool = true) async -> VehicleListRefreshOutcome {
        guard let service else { return .unavailable }
        do {
            let previousVehicleID = selected?.controlID
            let list = try await service.vehicles()
            vehicles = list
            // Keep a manual selection while it still exists; otherwise default to the first car,
            // including multi-vehicle accounts and when the previous car was removed.
            selected = list.first { $0.controlID == selected?.controlID } ?? list.first
            if clearSnapshot || selected == nil || selected?.controlID != previousVehicleID {
                snapshot = .empty
            }
            if let car = selected, car.isQQ { airTemperature = 25; airMinutes = 5 }
            if list.isEmpty { alertMessage = provider == .qq ? "QQ 列表暂无车辆，授权账号可在 QQ 车辆管理中手动添加已授权 VIN。" : "当前账号下暂无绑定车辆" }
            return .success
        } catch {
            let message = ErrorFormatter.message(for: error)
            if !(await handleSessionExpiry(error)) { alertMessage = message }
            return .failure(message: Self.vehicleListRefreshMessage(for: error))
        }
    }

    /// Do not return arbitrary localized errors, request URLs or response bodies
    /// through the digital-key feedback contract.
    private static func vehicleListRefreshMessage(for error: Error) -> String {
        if let expired = error as? SessionExpiredError { return expired.localizedDescription }
        if let urlError = error as? URLError {
            return urlError.code == .timedOut
                ? "读取车辆列表超时，请检查网络后重试。"
                : "读取车辆列表时网络连接失败，请检查网络后重试。"
        }
        if let chery = error as? CheryError {
            if case .business(let code) = chery,
               code.range(of: "^[A-Za-z0-9_-]{1,40}$", options: .regularExpression) == nil {
                return "车辆服务暂未返回可用列表，请稍后重试。"
            }
            return ErrorFormatter.message(for: chery)
        }
        return "暂时无法读取车辆列表，请稍后重试；仍有问题时可导出记录反馈。"
    }

    private func refreshSelectedState() async {
        guard let car = selected, car.supportsRemoteControl || car.isJetour, let service else { return }
        beginStateRefresh(); defer { endStateRefresh() }
        do {
            await refreshPermissions(for: car)
            let result = try await service.state(vin: car.vin)
            if selected?.vin == car.vin {
                snapshot = result
                if !isDemo {
                    await LocalReminderCenter.shared.handleSnapshotUpdate(car: car, snapshot: result)
                }
            }
        } catch { if !(await handleSessionExpiry(error)) { alertMessage = ErrorFormatter.message(for: error) } }
    }
    private func rememberClimate(temperature: Int, minutes: Int, vin: String) {
        airTemperature = temperature; airMinutes = minutes
        temperatures[vin] = temperature; durations[vin] = minutes
    }
    private func performDemo(_ action: VehicleAction, temperature: Int, minutes: Int, car: Vehicle) async {
        isBusy = true; activeAction = action
        banner = .working("演示：正在发送「\(action.title)」…")
        defer { isBusy = false; activeAction = nil }
        try? await Task.sleep(for: .milliseconds(650))
        switch action {
        case .lock: snapshot.isLocked = true
        case .unlock: snapshot.isLocked = false
        case .engineStart: snapshot.isEngineRunning = true
        case .engineStop: snapshot.isEngineRunning = false
        case .windowClose: snapshot.windowState = "已关闭"
        case .windowVent: snapshot.windowState = "通风中"
        case .windowOpen: snapshot.windowState = "已打开"
        case .airOn: snapshot.isAirOn = true; rememberClimate(temperature: temperature, minutes: minutes, vin: car.vin)
        case .airOff: snapshot.isAirOn = false
        default: break
        }
        snapshot.updatedAt = "演示 · " + Date.now.formatted(date: .omitted, time: .shortened)
        demoSnapshots[car.vin] = snapshot
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        banner = .success("演示：\(action.title)已执行")
        scheduleBannerDismiss()
    }
    private func demoSnapshot(for car: Vehicle) -> VehicleSnapshot {
        #if DEBUG
        if car.isSTSP && ProcessInfo.processInfo.arguments.contains("--demo-stsp") {
            return VehicleSnapshot(stsp: .object(["doorLock": .string("0"), "trunkDoor": .string("0"), "electricitySurplus": .number(70.4), "electricitymileage": .number(135), "mileageSurplus": .number(397), "oilSurplus": .number(53), "odometer": .number(12345), "time": .string("STSP 演示数据")]))
        }
        if car.isPureElectric && ProcessInfo.processInfo.arguments.contains("--demo-pure-electric") {
            return VehicleSnapshot(from: .object(["electricitySurplus": .number(39), "pureElectricRange": .number(201), "electricitymileageCltc": .number(258), "electricitymileageWltc": .number(215), "oilSurplus": .number(65535), "mileageSurplus": .number(0), "odometer": .number(2105), "doorLock": .string("0"), "engineState": .string("0"), "time": .string("纯电车型演示")]))
        }
        #endif

        if let saved = demoSnapshots[car.vin] { return saved }
        let second = car.vin.hasSuffix("1")
        if car.isQQ {
            return VehicleSnapshot(from: .object(["electricitySurplus": .number(second ? 78 : 62), "pureElectricRange": .number(second ? 265 : 218), "odometer": .number(second ? 4320 : 8960), "doorLock": .string("0"), "airState": .string("1"), "windowStatus": .string("0"), "time": .string("演示 · " + Date.now.formatted(date: .omitted, time: .shortened))]), protocolName: "qq")
        }
        var state = VehicleSnapshot(isLocked: true, isEngineRunning: false, isAirOn: false, windowState: "已关闭", fuelPercent: second ? "62" : "76", rangeKm: second ? "416" : "528", odometerKm: second ? "6820" : "12860", updatedAt: "演示 · " + Date.now.formatted(date: .omitted, time: .shortened))
        state.tyres = TyreReading.from(.object([
            "leftFrontTyrekPa": .number(second ? 238 : 246),
            "rightFrontTyrekPa": .number(second ? 240 : 250),
            "leftRearTyrekPa": .number(second ? 235 : 244),
            "rightRearTyrekPa": .number(second ? 239 : 248),
            "lFrontTyreTemp": .number(24), "rFrontTyreTemp": .number(25),
            "lRearTyreTemp": .number(23), "rRearTyreTemp": .number(24)
        ]))
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo-tyres") {
            state.tyres = TyreReading.from(.object([
                "leftFrontTyrekPa": .number(246), "rightFrontTyrekPa": .number(250),
                "leftRearTyrekPa": .number(246), "rightRearTyrekPa": .number(250),
                "lFrontTyreTemp": .number(9), "rFrontTyreTemp": .number(11),
                "lRearTyreTemp": .number(12), "rRearTyreTemp": .number(9)
            ]))
        }
        if ProcessInfo.processInfo.arguments.contains("--demo-closure-warning") {
            var fields: [String: JSON] = ["trunkDoor": .string("1")]
            for position in ["frontLeft", "frontRight", "backLeft", "backRight"] {
                fields[position + "WindowState"] = .string(position == "frontLeft" ? "1" : "2")
                fields[position + "Door"] = .string("0")
            }
            state.closureReadings = VehicleClosureReading.from(.object(fields))
            state.windowReadings = VehicleWindowReading.readings(.object(fields))
            state.windowState = VehicleWindowReading.summary(state.windowReadings)
        }
        if ProcessInfo.processInfo.arguments.contains("--demo-fuel") {
            state.averageFuelConsumption = "7.1"
            state.rangeKm = "426"; state.fuelPercent = "60"; state.odometerKm = "59180"
        }
        if ProcessInfo.processInfo.arguments.contains("--demo-energy") {
            state.batteryPercent = "68"
            state.electricRangeKm = "82"
        }
        #endif
        return state
    }
    private func scheduleBannerDismiss(after seconds: Double = 3) {
        let current = banner
        Task { try? await Task.sleep(for: .seconds(seconds)); if banner == current { banner = .idle } }
    }
    /// 手动关闭成功/失败提示（待确认的回执需走「查询 / 忽略」）。
    func dismissTransientBanner() {
        switch banner {
        case .failure, .success: banner = .idle
        default: break
        }
    }
    private static func actionTitle(_ raw: String) -> String {
        if let action = VehicleAction(rawValue: raw) { return action.title }
        if ControlLibrary.definition(raw) != nil || raw.hasPrefix("zhiyun:") { return ControlLibrary.title(raw) }
        switch raw {
        case "lock": return "锁车"; case "unlock": return "解锁"
        case "engine_start", "engine": return "发动机控制"
        case "window_close", "window_open", "window_vent": return "车窗控制"
        case "tailgate": return "尾门控制"; case "find_car": return "鸣笛闪灯"
        case "air": return "空调控制"; default: return "车控"
        }
    }
}

#if DEBUG
/// Login UI preview has no access to stored accounts or vehicle journals.
private final class LoginPreviewCredentialStore: VehicleCredentialStore, @unchecked Sendable {
    func loadSession() throws -> Session? { nil }
    func saveSession(_ value: Session) throws { throw CheryError.unsupported }
    func clearSession() throws {}
    func loadTicket() throws -> CommandTicket? { nil }
    func saveTicket(_ value: CommandTicket) throws { throw CheryError.unsupported }
    func clearTicket() throws {}
}
#endif

#if DEBUG
/// Explicit UI-test fixtures. They never reach a network or send a real SMS.
private actor LoginPreviewSMSTransport: HTTPTransport {
    let mode: String
    init(mode: String) { self.mode = mode }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        guard url.path == "/api/v1/common/mobile/sms" else { throw CheryError.unsupported }
        if mode == "--preview-sms-timeout" { throw URLError(.timedOut) }
        if mode == "--preview-sms-slider" { return .init(status: 400, body: "{\"status\":400,\"message\":\"请先完成滑块验证\"}") }
        if mode == "--preview-sms-generic" { return .init(status: 400, body: "{\"status\":5001,\"message\":\"请求参数格式不正确\"}") }
        return .init(status: 200, body: "{\"status\":200,\"data\":{\"accepted\":true}}")
    }
}
#endif
