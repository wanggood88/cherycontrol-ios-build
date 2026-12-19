import Foundation

/// Resolves only well-defined basic pairs. Saved raw protocol parameters stay fixed.
public struct ControlTileState: Equatable, Sendable {
    public let title: String
    public let hint: String
    public let icon: String
    public let active: Bool
    public let resolved: ConfiguredControl

    public init(control: ConfiguredControl, snapshot: VehicleSnapshot) {
        guard let action = control.basicAction else {
            title = control.title; icon = control.icon; active = false; resolved = control
            hint = control.opensQQChargeSchedule ? "点按打开预约设置" : "已保存参数 · 点按执行"
            return
        }
        var state: String?
        var next = action
        var highlighted = false
        var stateIcon = control.icon
        switch action {
        case .lock, .unlock:
            if let locked = snapshot.isLocked {
                state = locked ? "已锁车" : "已解锁"; next = locked ? .unlock : .lock; highlighted = locked
                stateIcon = locked ? VehicleAction.lock.icon : VehicleAction.unlock.icon
            }
        case .airOn, .airOff:
            if let on = snapshot.isAirOn {
                state = on ? "空调已开启" : "空调已关闭"; next = on ? .airOff : .airOn; highlighted = on
            }
        case .engineStart, .engineStop:
            if let on = snapshot.isEngineRunning {
                state = on ? "发动机运行中" : "发动机已停止"; next = on ? .engineStop : .engineStart; highlighted = on
            }
        case .windowClose, .windowOpen, .windowVent:
            if let windows = snapshot.windowState, ["已关闭", "未关闭", "已打开", "通风中", "部分开启"].contains(windows) {
                state = "车窗" + windows
                highlighted = windows != "已关闭"
                if action != .windowVent { next = windows == "已关闭" ? .windowOpen : .windowClose }
            }
        default: break
        }
        let follows = control.followsVehicleState && control.supportsStateFollowing && control.parameters.isEmpty
        if !follows || state == nil { next = action }
        var effective = control
        effective.action = "basic:" + next.rawValue
        // Confirmation must name the actual next operation, not the stored opposite operation.
        effective.title = next.title
        resolved = effective
        let automaticTitle = control.title == action.title
        title = follows && automaticTitle ? (state ?? control.title) : control.title
        icon = follows && state != nil ? stateIcon : control.icon
        active = highlighted
        if control.supportsStateFollowing || action == .windowVent {
            hint = (state ?? "状态未知") + " · " + (follows && state != nil ? "点按" : "执行") + next.title
        } else { hint = "点按确认操作" }
    }

    /// Never reinterpret a confirmation after newer telemetry changes the next action.
    public static func confirmed(_ control: ConfiguredControl, snapshot: VehicleSnapshot, expectedAction: String) throws -> ConfiguredControl {
        let current = Self(control: control, snapshot: snapshot).resolved
        guard current.action == expectedAction else {
            throw VehicleShortcutError("车况已变化，按钮对应的操作已更新，请重新点按并确认。")
        }
        return current
    }
}
