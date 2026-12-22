import CheryVehicleSDK
import Foundation

/// The app owns secure persistence; the SDK owns protocol and transport.
public protocol VehicleCredentialStore: Sendable {
    func loadSession() throws -> Session?
    func saveSession(_ session: Session) throws
    func clearSession() throws
    func loadTicket() throws -> CommandTicket?
    func saveTicket(_ ticket: CommandTicket) throws
    func clearTicket() throws
    func loadQQBinding() throws -> QQManualBinding?
    func saveQQBinding(_ value: QQManualBinding?) throws
}
public struct QQManualBinding: Codable, Sendable { public let phone: String; public let vin: String }
public extension VehicleCredentialStore {
    func loadQQBinding() throws -> QQManualBinding? { nil }
    func saveQQBinding(_ value: QQManualBinding?) throws { throw CheryError.unsupported }
}
public struct SecureQQStore: VehicleCredentialStore {
    public init() {}
    public func loadSession() throws -> Session? { try KeychainStore.loadQQSession() }
    public func saveSession(_ value: Session) throws { try KeychainStore.saveQQSession(value) }
    public func clearSession() throws { try KeychainStore.clearQQSession() }
    public func loadTicket() throws -> CommandTicket? { try KeychainStore.loadQQTicket() }
    public func saveTicket(_ value: CommandTicket) throws { try KeychainStore.saveQQTicket(value) }
    public func clearTicket() throws { try KeychainStore.clearQQTicket() }
    public func loadQQBinding() throws -> QQManualBinding? { try KeychainStore.loadQQBinding() }
    public func saveQQBinding(_ value: QQManualBinding?) throws { try KeychainStore.saveQQBinding(value) }
}
public struct SecureVehicleStore: VehicleCredentialStore {
    public init() {}
    public func loadSession() throws -> Session? { try KeychainStore.loadSession() }
    public func saveSession(_ session: Session) throws { try KeychainStore.saveSession(session) }
    public func clearSession() throws { try KeychainStore.clearSession() }
    public func loadTicket() throws -> CommandTicket? { try KeychainStore.loadTicket() }
    public func saveTicket(_ ticket: CommandTicket) throws { try KeychainStore.saveTicket(ticket) }
    public func clearTicket() throws { try KeychainStore.clearTicket() }
}

public struct SecureMiniProgramStore: VehicleCredentialStore {
    public init() {}
    public func loadSession() throws -> Session? { try KeychainStore.loadMiniProgramSession() }
    public func saveSession(_ value: Session) throws { try KeychainStore.saveMiniProgramSession(value) }
    public func clearSession() throws { try KeychainStore.clearMiniProgramSession() }
    // Share the unresolved-command journal, preventing a channel switch from bypassing it.
    public func loadTicket() throws -> CommandTicket? { try KeychainStore.loadTicket() }
    public func saveTicket(_ value: CommandTicket) throws { try KeychainStore.saveTicket(value) }
    public func clearTicket() throws { try KeychainStore.clearTicket() }
}

public struct PendingReceiptUnavailable: LocalizedError {
    public init() {}
    public var errorDescription: String? { "这次提交未取得服务端回执编号（可能请求超时），暂时无法查询，不代表车辆没有执行。请核实车辆实际状态后处理旧记录，勿重复发送。" }
}

public struct SessionExpiredError: LocalizedError, Sendable {
    public let credentialsCleared: Bool
    public init(credentialsCleared: Bool = true) { self.credentialsCleared = credentialsCleared }
    public var errorDescription: String? {
        "登录已过期，请重新登录。" + (credentialsCleared ? "" : "本机凭证清理失败，请解锁设备后重新登录。")
    }
    static func matches(_ error: Error) -> Bool {
        if let error = error as? QQLoginError, error.code == "401" { return true }
        switch error {
        case CheryError.authentication, CheryError.http(401): return true
        default: return false
        }
    }
}

public actor VehicleService {
    private let client: CheryClient
    private let store: any VehicleCredentialStore
    private let qqMode: Bool
    private let miniProgramMode: Bool
    private var active = false
    private let journal: PendingCommandJournal
    private var pending: CommandTicket? { journal.current }
    public init(config: Config, transport: any HTTPTransport = DiagnosticNetworkTransport(), store: (any VehicleCredentialStore)? = nil, qqMode: Bool = false, loginChannel: CheryLoginChannel? = nil) throws {
        let channel: CheryLoginChannel = qqMode ? .app : (loginChannel ?? (UserDefaults.standard.bool(forKey: "chery.miniProgramLogin") ? .miniProgram : .app))
        let store: any VehicleCredentialStore = store ?? (channel == .miniProgram ? SecureMiniProgramStore() as any VehicleCredentialStore : SecureVehicleStore())
        self.store = store
        self.qqMode = qqMode
        self.miniProgramMode = channel == .miniProgram
        let journal = try PendingCommandJournal(store: store)
        self.journal = journal
        client = try CheryClient(config: config, transport: PasswordLoginDiagnosticsTransport(base: DiagnosticTransport(base: transport, envelopeKey: Data(base64Encoded: config.app_body_key_base64))), loginChannel: channel, beforeSubmit: { ticket in
            try journal.save(ticket)
            DiagnosticLog.shared.record("command.pre_submit", ["action": ticket.action, "vin": ticket.vin, "seq": ticket.seq, "platform": ticket.platform])
        })
    }
    #if DEBUG
    /// Explicit diagnostic launch only. Returns presence flags, never credential values.
    public func inspectPlatformCredentials() async throws -> [String: Bool] {
        try await operation {
            try await client.refreshSDKToken()
            let session = await client.exportSession()
            return Dictionary(uniqueKeysWithValues: ["sdk_token", "userId", "dtspUserId", "stspUserId", "appSecret"].map {
                ($0, !(session.sdk[$0]?.text ?? "").isEmpty)
            })
        }
    }
    #endif
    public func pendingCommand() -> CommandTicket? { pending }
    public func restore() async throws -> Bool {
        guard !active else { throw CheryError.busy }
        active = true; defer { active = false }
        guard let session = try store.loadSession() else { return false }
        try await client.importSession(session)
        return !(session.app["accessToken"]?.text ?? "").isEmpty
    }
    private func operation<T>(requiresSession: Bool = true, _ work: () async throws -> T) async throws -> T {
        guard !active else { throw CheryError.busy }
        active = true; defer { active = false }
        do {
            let value = try await work()
            try store.saveSession(await client.exportSession())
            return value
        } catch {
            if requiresSession && SessionExpiredError.matches(error) {
                // Never persist the rejected session again. Keep unresolved controls intact.
                var cleared = true
                do { try store.clearSession() } catch { cleared = false }
                try await client.clearSession()
                throw SessionExpiredError(credentialsCleared: cleared)
            }
            // A failed read may have refreshed credentials before a network failure.
            try? store.saveSession(await client.exportSession())
            throw error
        }
    }
    public func imageChallenge(phone: String) async throws -> String {
        guard qqMode else { throw CheryError.unsupported }
        return try await operation(requiresSession: false) {
            try store.saveSession(await client.exportSession())
            return try await client.qqImageChallenge(phone: phone)
        }
    }
    public func login(phone: String, password: String) async throws {
        guard !qqMode else { throw VehicleShortcutError("QQ 请使用图片验证码及短信登录。") }
        do { try await operation(requiresSession: false) { try await client.login(phone: phone, password: password) } }
        catch let failure as PasswordLoginFailure { throw failure.redacting(phone: phone, password: password) }
    }
    /// Sending a code must not refresh, replace, or persist the previous account session.
    public func sendSMSCode(phone: String, slideVerifyParam: JSON = .null) async throws -> JSON {
        guard !active else { throw CheryError.busy }
        active = true; defer { active = false }
        do {
            if qqMode { try await client.sendQQSMS(phone: phone, imageCode: slideVerifyParam["imageCode"].text); return .null }
            return try await client.sendSMSCode(phone: phone, slideVerifyParam: slideVerifyParam)
        }
        catch let failure as PasswordLoginFailure { throw failure.redacting(phone: phone) }
    }
    public func sendSMSCode(phone: String, slider: SliderSession) async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        guard !active else { throw CheryError.busy }
        active = true; defer { active = false }
        do { return try await client.sendSMSCode(phone: phone, slider: slider) }
        catch let failure as PasswordLoginFailure { throw failure.redacting(phone: phone) }
    }
    public func loginSMS(phone: String, code: String) async throws {
        if miniProgramMode {
            guard !active else { throw CheryError.busy }
            active = true; defer { active = false }
            let previous = await client.exportSession()
            do {
                try await client.loginSMS(phone: phone, code: code)
                try store.saveSession(await client.exportSession())
            } catch {
                // Login and durable storage commit together; do not persist a failed replacement.
                try? await client.importSession(previous)
                if let failure = error as? PasswordLoginFailure { throw failure.redacting(phone: phone, code: code) }
                throw error
            }
            return
        }
        do { try await operation(requiresSession: false) {
            if qqMode {
                do { try await client.loginQQSMS(phone: phone, code: code) }
                catch CheryError.http(401) {
                    throw VehicleShortcutError("奇瑞 QQ 登录请求被拒绝（HTTP 401）。尚未登录成功，不代表已有登录态过期；请确认填写的是短信验证码。若仍失败，请导出诊断日志核对登录协议。")
                }
                try store.saveQQBinding(nil)
            } else { try await client.loginSMS(phone: phone, code: code) }
        } }
        catch let failure as PasswordLoginFailure { throw failure.redacting(phone: phone, code: code) }
    }
    private func qqVehicles() async throws -> [Vehicle] {
        let rows = try await client.qqVehicles()
        guard Set(rows.map { $0["vinCode"].text }).count == rows.count else { throw CheryError.protocolError }
        var cars = try rows.map { row -> Vehicle in
            var car = try Vehicle(vin: row["vinCode"].text, name: [row["carName"].text, row["carModel"].text].first { !$0.isEmpty } ?? "我的 QQ", platform: "qq")
            car.powertrain = "electric"
            return car
        }
        let session = await client.exportSession()
        if let binding = try store.loadQQBinding(), binding.phone == session.phone, !cars.contains(where: { $0.vin == binding.vin }) {
            var car = try Vehicle(vin: binding.vin, name: "手动添加的 QQ", platform: "qq")
            car.powertrain = "electric"; cars.append(car)
        }
        return cars
    }
    private func requireQQVehicle(_ vin: String) async throws {
        guard try await qqVehicles().contains(where: { $0.vin == vin }) else { throw CheryError.invalidInput }
    }
    public func addManualVehicle(vin: String) async throws {
        guard qqMode else { throw CheryError.unsupported }
        try await operation {
            guard pending == nil else { throw CheryError.busy }
            _ = try await client.readNtspState(vin: vin)
            let session = await client.exportSession()
            try store.saveQQBinding(QQManualBinding(phone: session.phone, vin: vin))
        }
    }
    public func vehicles() async throws -> [Vehicle] {
        try await operation { if qqMode { return try await qqVehicles() }; return try await client.vehicles().map(Vehicle.init) }
    }
    public func accountDetails() async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.accountDetails() }
    }
    public func dailySignIn() async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.dailySignIn() }
    }
    public func appWebAccessToken() async throws -> String {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.appWebAccessToken() }
    }
    public func maintenanceHistory(pageNo: Int = 1, pageSize: Int = 10) async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.maintenanceHistory(pageNo: pageNo, pageSize: pageSize) }
    }
    public func tripRecords(vin: String) async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.tripRecords(vin: vin) }
    }
    public func oneDayTrips(day: String, vin: String) async throws -> JSON {
        guard !qqMode else { throw CheryError.unsupported }
        return try await operation { try await client.oneDayTrips(day: day, vin: vin) }
    }
    public func state(vin: String) async throws -> VehicleSnapshot {
        try await operation {
            if qqMode { try await requireQQVehicle(vin); return VehicleSnapshot(from: try await client.readNtspState(vin: vin), protocolName: "qq") }
            let cars = try await client.vehicles().filter { $0["vin"].text == vin }
            guard cars.count == 1 else { throw CheryError.invalidInput }
            let raw = try await client.state(vin: vin)
            return cars[0]["platform"].text == "2" ? VehicleSnapshot(stsp: raw) : VehicleSnapshot(from: raw, protocolName: cars[0]["platform"].text == "1" ? "dtsp" : "ntsp")
        }
    }
    public func location(vin: String) async throws -> VehicleCoordinate {
        try await operation {
            if qqMode {
                try await requireQQVehicle(vin)
                let state = try await client.readNtspState(vin: vin)
                do { return try VehicleCoordinate(json: state, expectedVIN: vin) }
                catch is VehicleLocationError {
                    return try VehicleCoordinate(json: await client.queryNtspVehicle(vin: vin, path: "/asd/v1/vehicle/location"), expectedVIN: vin)
                }
            }
            let cars = try await client.vehicles().filter { $0["vin"].text == vin }
            guard cars.count == 1 else { throw CheryError.invalidInput }
            if ["1", "2"].contains(cars[0]["platform"].text) {
                return try VehicleCoordinate(json: await client.state(vin: vin), expectedVIN: vin)
            }
            let location = try await client.query(path: "/asd/v1/vehicle/location", vin: vin)
            do { return try VehicleCoordinate(json: location, expectedVIN: vin) }
            catch is VehicleLocationError {
                return try VehicleCoordinate(json: await client.state(vin: vin), expectedVIN: vin)
            }
        }
    }
    public func permissions(vin: String) async throws -> JSON {
        try await operation { try await client.permissions(vin: vin) }
    }
    public func readData(_ key: String, parameters: [String: JSON], vin: String) async throws -> JSON {
        try await operation {
            guard parameters["vin"] == nil, parameters["seq"] == nil else { throw CheryError.invalidInput }
            if qqMode {
                guard parameters.isEmpty else { throw CheryError.invalidInput }
                try await requireQQVehicle(vin)
                switch key {
                case "state": return try await client.readNtspState(vin: vin)
                case "charge": return try await client.qqChargeSchedule(vin: vin)
                default: throw CheryError.unsupported
                }
            }
            if key == "state", parameters.isEmpty { return try await client.state(vin: vin) }
            if key == "permissions", parameters.isEmpty { return try await client.permissions(vin: vin) }
            if ["driveState", "driveLast", "driveDetail"].contains(key) {
                let vehicles = try await client.vehicles()
                guard let car = vehicles.first(where: { $0["vin"].text == vin }) else { throw CheryError.invalidInput }
                if car["platform"].text == "1" {
                    guard parameters.isEmpty else { throw CheryError.invalidInput }
                    switch key {
                    case "driveState": return try await client.tripRecordState(vin: vin)
                    case "driveLast": return try await client.lastTrip(vin: vin)
                    default: return try await client.lastTripDetail(vin: vin)
                    }
                }
            }
            let cars = try await client.vehicles().filter { $0["vin"].text == vin }
            guard cars.count == 1 else { throw CheryError.invalidInput }
            guard cars[0]["platform"].text != "2" else { throw CheryError.unsupported }
            guard let path = VehicleDataLibrary.paths[key] else { throw CheryError.unsupported }
            return try await client.query(path: path, params: parameters, vin: vin)
        }
    }
    public func submit(_ action: VehicleAction, vin: String, airTemp: Int = 24, airMinutes: Int = 10) async throws -> CommandTicket {
        try await submitProtected {
            if qqMode {
                try await requireQQVehicle(vin)
                let qqAction = try QQControlPolicy.action(action, temperature: airTemp, minutes: airMinutes)
                return try await client.qqControl(vin: vin, action: qqAction)
            }
            guard let car = try await client.vehicles().map(Vehicle.init).first(where: { $0.vin == vin }) else { throw CheryError.invalidInput }
            if car.isPureElectric && [.engineStart, .engineStop].contains(action) { throw VehicleShortcutError("纯电车型不支持燃油发动机启停，请使用车型对应的电源控制。") }
            guard ControlLibrary.allows("basic:" + action.rawValue, vehicle: car) else { throw CheryError.unsupported }
            return try await action.submit(using: client, vin: vin, airTemp: airTemp, airMinutes: airMinutes)
        }
    }
    public func submitConfigured(_ control: ConfiguredControl, vin: String) async throws -> CommandTicket {
        guard !control.opensQQChargeSchedule else { throw CheryError.unsupported }
        return try await submitProtected {
            if qqMode {
                try await requireQQVehicle(vin)
                guard control.action == "qq:chargeSchedule" else { throw CheryError.unsupported }
                let plan = try QQChargePlan(parameters: control.parameters)
                return try await client.setQQChargeSchedule(vin: vin, start: plan.start, end: plan.end, weekdays: plan.weekdays, enabled: plan.enabled, planEnabled: plan.planEnabled)
            }
            guard let car = try await client.vehicles().map(Vehicle.init).first(where: { $0.vin == vin }) else { throw CheryError.invalidInput }
            try ControlLibrary.validate(control, vehicle: car)
            if let feature = STSPFeatureOptions.feature(control.action) {
                return try await client.submitSTSPFeature(vin: vin, feature: feature, parameters: STSPFeatureOptions.normalized(control.parameters, action: control.action))
            }
            return try await client.submitUnverified(action: control.action, params: control.parameters, vin: vin, allowUnverified: true)
        }
    }
    private func submitProtected(_ send: () async throws -> CommandTicket) async throws -> CommandTicket {
        guard pending == nil else { throw CheryError.busy }
        do {
            let ticket = try await operation {
                if VehicleControlAuthentication.enabled { try await VehicleControlAuthentication.verify() }
                return try await send()
            }
            try journal.save(ticket)
            return ticket
        } catch {
            // Once a request has been journaled, a transport/storage failure must keep its original ticket.
            switch error {
            case is STSPError, is DTSPWakeupError, is DTSPParameterError, CheryError.business, CheryError.authentication:
                if pending != nil { try journal.clear() }
            case CheryError.http(let code) where code < 500:
                if pending != nil { try journal.clear() }
            default: break
            }
            throw error
        }
    }
    public func result(wait: Bool, timeout: TimeInterval = 50, interval: TimeInterval = 3) async throws -> CommandResult {
        guard let ticket = pending else { throw CheryError.invalidInput }
        guard !ticket.seq.isEmpty else { throw PendingReceiptUnavailable() }
        let result = try await operation {
            if wait { return try await client.waitForCommand(ticket, timeout: timeout, interval: interval) }
            return try await client.commandResult(ticket)
        }
        DiagnosticLog.shared.record("command.receipt", ["action": ticket.action, "vin": ticket.vin, "seq": ticket.seq, "status": result.status, "result": result.result, "reasons": result.reasons.map { $0.text }, "message": result.message])
        if result.status == "success" || result.status == "failed" {
            try journal.clear()
        }
        return result
    }
    /// Only forget the local tracking record after the user checks the vehicle.
    /// This does not cancel the remote command or submit another one.
    public func dismissPendingCommand(expectedSequence: String) throws {
        guard !active else { throw CheryError.busy }
        guard let ticket = pending, ticket.seq == expectedSequence else { throw CheryError.invalidInput }
        try journal.clear()
        DiagnosticLog.shared.record("command.dismiss_local", ["seq": expectedSequence])
    }

    public func logout() async throws {
        guard !active else { throw CheryError.busy }
        active = true; defer { active = false }
        try store.clearSession()
        try await client.clearSession()
        // An unresolved command survives logout, app restart, and a failed receipt query.
    }
}

/// Keep an in-memory copy as well as the durable ticket: a temporary Keychain read failure
/// after submission must never make an unresolved command look absent.
private final class PendingCommandJournal: @unchecked Sendable {
    private let lock = NSLock()
    private let store: any VehicleCredentialStore
    private var value: CommandTicket?
    init(store: any VehicleCredentialStore) throws { self.store = store; value = try store.loadTicket() }
    var current: CommandTicket? { lock.withLock { value } }
    func save(_ ticket: CommandTicket) throws {
        try lock.withLock { try store.saveTicket(ticket); value = ticket }
    }
    func clear() throws { try lock.withLock { try store.clearTicket(); value = nil } }
}

public extension VehicleAction {
    func submit(using client: CheryClient, vin: String, airTemp: Int = 24, airMinutes: Int = 10) async throws -> CommandTicket {
        switch self {
        case .lock: return try await client.lock(vin: vin)
        case .unlock: return try await client.unlock(vin: vin, allowUnverified: true)
        case .engineStart: return try await client.startEngine(minutes: 15, vin: vin)
        case .engineStop: return try await client.stopEngine(vin: vin, allowUnverified: true)
        case .windowClose: return try await client.controlWindows(mode: "close", vin: vin)
        case .windowOpen: return try await client.controlWindows(mode: "open", vin: vin)
        case .windowVent: return try await client.controlWindows(mode: "vent", vin: vin)
        case .tailgateOpen: return try await client.controlTailgate(mode: "open", vin: vin, allowUnverified: true)
        case .tailgateClose: return try await client.controlTailgate(mode: "close", vin: vin, allowUnverified: true)
        case .findCar: return try await client.submitUnverified(action: "find_car", params: ["controlType": .number(3)], vin: vin, allowUnverified: true)
        case .airOn:
            guard (16...30).contains(airTemp), (5...30).contains(airMinutes) else { throw CheryError.invalidInput }
            return try await client.submitUnverified(action: "air", params: ["airControlType": .string("1"), "temperature": .string(String(airTemp)), "times": .string(String(airMinutes))], vin: vin, allowUnverified: true)
        case .airOff:
            return try await client.submitUnverified(action: "air", params: ["airControlType": .string("0")], vin: vin, allowUnverified: true)
        }
    }
}

public enum VehicleLocationError: LocalizedError {
    case invalidCoordinate
    public var errorDescription: String? { "车辆本次未返回有效经纬度，请稍后刷新。不会使用空值、无效值或 (0,0) 作为定位。" }
}

public struct VehicleCoordinate: Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public init(json: JSON, expectedVIN: String? = nil) throws {
        if let expectedVIN, !json["vin"].text.isEmpty, json["vin"].text != expectedVIN { throw CheryError.protocolError }
        // Accept coordinate aliases without guessing units or silently replacing malformed values with 0,0.
        let value = json["location"].object != nil ? json["location"] : json
        if let expectedVIN, !value["vin"].text.isEmpty, value["vin"].text != expectedVIN { throw CheryError.protocolError }
        func number(_ primary: String, _ alias: String) throws -> Double {
            let fields = [value[primary], value[alias]].filter { $0 != .null && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let numbers = try fields.map { field -> Double in
                guard let result = Double(field.text.trimmingCharacters(in: .whitespacesAndNewlines)), result.isFinite else { throw VehicleLocationError.invalidCoordinate }
                return result
            }
            guard let first = numbers.first, numbers.allSatisfy({ $0 == first }) else { throw VehicleLocationError.invalidCoordinate }
            return first
        }
        let lat = try number("latitude", "lat"), lon = try number("longitude", "lon")
        guard (-90...90).contains(lat), (-180...180).contains(lon), lat != 0 || lon != 0 else { throw VehicleLocationError.invalidCoordinate }
        latitude = lat; longitude = lon
    }
}
