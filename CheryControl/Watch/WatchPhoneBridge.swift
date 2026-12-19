import Foundation
import WatchConnectivity

@MainActor
final class WatchPhoneBridge: NSObject, WCSessionDelegate {
    static let shared = WatchPhoneBridge()
    private var state: WatchVehicleState?
    private var processing = false
    private let journal = WatchCommandJournal(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("WatchCommands/requests.json"))
    override private init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    private func configuration(_ model: AppModel) -> String {
        [WatchSettingsStore().revision, model.provider.rawValue, String(model.airTemperature), String(model.airMinutes)].joined(separator: ":")
    }
    func publish(model: AppModel) {
        if model.loggedIn, !model.isDemo, let car = model.selected {
            let s = model.snapshot
            var details = [s.isLocked.map { $0 ? "已锁车" : "未锁车" } ?? "门锁未知",
                           s.isAirOn.map { $0 ? "空调开启" : "空调关闭" } ?? "空调未知",
                           "车窗：" + (s.windowState ?? "未知")]
            let evRange = car.isPureElectric ? s.effectiveElectricRangeKm : s.electricRangeKm
            if !car.isPureElectric { details += ["油量 \(s.fuelPercent)%", "续航 \(s.rangeKm) km"] }
            if car.isPureElectric || s.hasElectricEnergy { details += ["电量 \(s.batteryPercent)%", "纯电续航 \(evRange) km"] }
            details += s.closureReadings.filter { $0.kind != .window }.map { $0.title + "：" + $0.label }
            details += s.tyres.map { $0.title + "胎压 " + $0.pressureText(unit: .kPa) + " kPa" }
            let buttons = WatchSettingsStore().actions.filter { ControlLibrary.allows("basic:" + $0.rawValue, vehicle: car) }
                .map { WatchButton(id: $0.rawValue, title: $0.title, icon: $0.icon) }
            var notice = "空调 \(model.airTemperature)℃ · \(model.airMinutes)分钟"
            if car.isSTSP { notice = "STSP 不设置运行时长，请自行确认关闭。" }
            if let age = s.freshnessNotice { notice += "\n" + age }
            state = WatchVehicleState(vehicleID: car.controlID, name: car.name, suffix: car.shortVIN, reportTime: s.updatedAt,
                                      receivedAt: Date(), details: details, buttons: buttons, notice: notice,
                                      dashboard: WatchDashboard(range: s.rangeKm, electricRange: evRange, fuel: s.fuelPercent, battery: s.batteryPercent, pureElectric: car.isPureElectric, locked: s.isLocked, airOn: s.isAirOn, windows: s.windowState))
        } else { state = nil }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let reply = WatchReply(status: "ready", message: state == nil ? "请在 iPhone 登录并选择车辆" : configuration(model), state: state)
        try? WCSession.default.updateApplicationContext(WatchWire.pack(reply))
    }
    private func save(_ request: WatchRequest, _ reply: WatchReply, sequence: String? = nil) throws {
        try journal.record(request, reply: reply, provider: AppModel.shared.provider.rawValue, sequence: sequence)
    }
    private func handle(_ request: WatchRequest) async -> WatchReply {
        let model = AppModel.shared
        func response(_ status: String, _ message: String) -> WatchReply { WatchReply(status: status, message: message, state: state) }
        guard request.version == 1 else { return response("failure", "版本不兼容，请更新手机与手表 App。") }
        let records: [String: WatchCommandRecord]
        do { records = try journal.load() }
        catch { return response("pending", "手机请求记录不可用，请先在手机核实原指令，勿重复发送。") }
        if request.kind == "command", let previous = records[request.id.uuidString] { return previous.reply }
        guard !processing else { return response(request.kind == "command" ? "pending" : "failure", "手机正在处理操作，请稍后查询结果。") }
        processing = true
        defer { processing = false; publish(model: model) }
        if request.kind == "refresh" {
            do {
                let (car, snapshot) = try await model.shortcutState(id: request.vehicleID)
                guard model.selected?.controlID == car.controlID else { return response("failure", "手机当前车辆已改变，请重新同步。") }
                model.snapshot = snapshot; publish(model: model)
                return response("ready", configuration(model))
            } catch { return response("failure", error.localizedDescription) }
        }
        if request.kind == "sync" { publish(model: model); return response("ready", state == nil ? "请在 iPhone 登录并选择车辆" : configuration(model)) }
        if request.kind == "receipt" {
            guard let previous = records[request.id.uuidString], previous.request.vehicleID == request.vehicleID else {
                return response("pending", "手机没有此请求的记录。请在手机核实车辆与回执，勿重复发送。")
            }
            if previous.reply.status != "pending" { return previous.reply }
            guard let sequence = previous.sequence, previous.provider == model.provider.rawValue else {
                return response("pending", "原请求没有可查询回执，或手机账号服务已切换。请在手机核实，勿重复发送。")
            }
            do {
                let (status, text) = try await model.watchReceipt(id: request.vehicleID, sequence: sequence)
                let reply = response(status, text)
                try save(previous.request, reply); return reply
            } catch {
                return response("pending", error.localizedDescription + " 请在手机查询原回执。")
            }
        }
        guard request.permitsCommand(now: Date(), vehicleID: model.selected?.controlID ?? "", configuration: configuration(model), actions: WatchSettingsStore().actions.map(\.rawValue)),
              model.loggedIn, !model.isDemo, !model.isBusy, model.pendingTicket == nil,
              model.selected?.controlID == request.vehicleID, request.configuration == configuration(model),
              let car = model.selected, let raw = request.action, let action = VehicleAction(rawValue: raw),
              WatchSettingsStore().actions.contains(action), ControlLibrary.allows("basic:" + raw, vehicle: car) else {
            return response("failure", "车辆、参数或按钮配置已变化，或手机正忙。请同步后重新确认。")
        }
        // Persist before submission: a lost reply or process restart must never resubmit this ID.
        do { try save(request, response("pending", "请求处理中或结果未确认，请查询原回执。")) }
        catch { return response("failure", "手机无法保存指令记录，本次没有提交。") }
        do {
            let text = try await model.shortcutControl(id: request.vehicleID, action: action, temperature: model.airTemperature, minutes: model.airMinutes)
            let reply = response("pending", text); try save(request, reply, sequence: model.pendingTicket?.seq); return reply
        } catch {
            let reply = response("pending", error.localizedDescription + " 请在手机查询并核实，勿重复发送。")
            try? save(request, reply, sequence: model.pendingTicket?.seq); return reply
        }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.publish(model: AppModel.shared) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in self.publish(model: AppModel.shared) } }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let request = WatchWire.unpack(WatchRequest.self, message) else {
            replyHandler(WatchWire.pack(WatchReply(status: "failure", message: "请求格式不兼容", state: nil))); return
        }
        Task { @MainActor in replyHandler(WatchWire.pack(await self.handle(request))) }
    }
}
