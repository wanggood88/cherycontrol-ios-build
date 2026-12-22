import SwiftUI

/// 车辆安全面板：门锁、车门、车窗、天窗、尾门状态 + 一键锁车/关窗/关尾门 + 防盗提醒开关。
struct HudSafetyPanel: View {
    let snapshot: VehicleSnapshot
    let palette: HudPalette
    let canCloseTailgate: Bool
    let canCloseSunroof: Bool
    let isBusy: Bool
    let theftAlarmLastSet: String
    let supportsTheftRemind: Bool
    let onLock: () -> Void
    let onCloseWindows: () -> Void
    let onCloseSunroof: () -> Void
    let onTailgate: () -> Void
    let onTheftToggle: (Bool) -> Void

    private var readings: [VehicleClosureReading] {
        VehicleClosureStatus(snapshot: snapshot).readings
    }

    private func kindState(_ kind: VehicleClosureReading.Kind) -> VehicleClosureReading.State {
        let items = readings.filter { $0.kind == kind }
        guard !items.isEmpty else { return .unknown }
        if items.contains(where: { $0.state == .notClosed }) { return .notClosed }
        if items.allSatisfy({ $0.state == .closed }) { return .closed }
        return .unknown
    }

    private var unclosedTitles: [String] {
        var titles = readings.filter { $0.kind != .trunk && $0.kind != .sunroof && $0.state == .notClosed }.map(\.title)
        if sunroof.isOpen {
            titles.append(sunroof == .tilted ? "天窗（翘起）" : "天窗")
        }
        return titles
    }

    /// 天窗状态由 `VehicleSnapshot.sunroof` 统一解析：`sunroofOperateState` 与 `sunroofState` 编码不同，
    /// 同时上报且冲突时以操作状态为准，避免刷新时在开/关之间跳变或直接显示「未上报」。
    private var sunroof: SunroofReading { snapshot.sunroof }

    private var sunroofValue: String {
        switch sunroof {
        case .closed: return "已关"
        case .open: return "已全开"
        case .tilted: return "翘起"
        case .unknown: return "未上报"
        }
    }

    private var sunroofColor: Color {
        switch sunroof {
        case .closed: return palette.good
        case .open, .tilted: return palette.warn
        case .unknown: return palette.faint
        }
    }

    private var lockState: VehicleClosureReading.State {
        guard let locked = snapshot.isLocked else { return .unknown }
        return locked ? .closed : .notClosed
    }

    private var lockValue: String {
        guard let locked = snapshot.isLocked else { return "未上报" }
        return locked ? "已锁" : "未锁"
    }

    private func stateValue(_ state: VehicleClosureReading.State, closed: String, open: String) -> String {
        switch state {
        case .closed: return closed
        case .notClosed: return open
        case .unknown: return "未上报"
        }
    }

    private func stateColor(_ state: VehicleClosureReading.State) -> Color {
        switch state {
        case .closed: return palette.good
        case .notClosed: return palette.warn
        case .unknown: return palette.faint
        }
    }

    private var theftSubtitle: String {
        if !supportsTheftRemind { return "当前车辆服务通道不支持防盗提醒" }
        if theftAlarmLastSet == "1" { return "最近下发：开启 · 以车辆回执为准" }
        if theftAlarmLastSet == "0" { return "最近下发：关闭 · 以车辆回执为准" }
        return "开启后车辆异常震动/移动时提醒（协议值以回执为准）"
    }

    private var theftOn: Bool { theftAlarmLastSet == "1" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            badgesRow
            if !unclosedTitles.isEmpty {
                Text("未关闭：" + unclosedTitles.joined(separator: "、"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.warn)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            quickActionsRow
            Divider().overlay(palette.stroke.opacity(0.6))
            theftRow
            sunroofFootnote
        }
        .padding(14)
        .hudPanel(palette, radius: 22)
    }

    @ViewBuilder
    private var sunroofFootnote: some View {
        if snapshot.sunroofConflict {
            let operate = snapshot.sunroofOperateRaw.isEmpty ? "—" : snapshot.sunroofOperateRaw
            let state = snapshot.sunroofStateRaw.isEmpty ? "—" : snapshot.sunroofStateRaw
            Text("天窗原始上报：operate \(operate) · state \(state)，已按操作状态显示。")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(palette.faint)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if sunroof == .unknown {
            let raw = snapshot.sunroofOperateRaw.isEmpty && snapshot.sunroofStateRaw.isEmpty
                ? ""
                : "（operate \(snapshot.sunroofOperateRaw.isEmpty ? "—" : snapshot.sunroofOperateRaw) · state \(snapshot.sunroofStateRaw.isEmpty ? "—" : snapshot.sunroofStateRaw)）"
            Text("天窗状态未上报\(raw)；尾门状态取自尾箱闭锁上报。")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(palette.faint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text("车辆安全")
                .font(.system(size: 12, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(palette.text)
            Spacer(minLength: 4)
            Text(safetySummary)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(safetySummaryColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var safetySummary: String {
        if lockState == .notClosed || kindState(.door) == .notClosed || kindState(.window) == .notClosed || kindState(.trunk) == .notClosed || sunroof.isOpen {
            return "存在未关/未锁"
        }
        if lockState == .unknown && kindState(.door) == .unknown && kindState(.window) == .unknown {
            return "状态待确认"
        }
        if lockState == .closed && kindState(.door) == .closed && kindState(.window) == .closed && kindState(.trunk) == .closed && sunroof != .unknown {
            return "已锁 · 门窗已关"
        }
        return "部分状态待确认"
    }

    private var safetySummaryColor: Color {
        if lockState == .notClosed || kindState(.door) == .notClosed || kindState(.window) == .notClosed || kindState(.trunk) == .notClosed || sunroof.isOpen {
            return palette.warn
        }
        if lockState == .closed && kindState(.door) == .closed && kindState(.window) == .closed && kindState(.trunk) == .closed && sunroof != .unknown {
            return palette.good
        }
        return palette.faint
    }

    private var badgesRow: some View {
        HStack(spacing: 6) {
            SafetyBadge(icon: "lock.fill", title: "门锁", value: lockValue,
                        color: stateColor(lockState), palette: palette)
            SafetyBadge(icon: "car.side", title: "车门", value: stateValue(kindState(.door), closed: "已关", open: "未关"),
                        color: stateColor(kindState(.door)), palette: palette)
            SafetyBadge(icon: "window.horizontal", title: "车窗", value: stateValue(kindState(.window), closed: "已关", open: "未关"),
                        color: stateColor(kindState(.window)), palette: palette)
            SafetyBadge(icon: "rectangle.topthird.inset.filled", title: "天窗", value: sunroofValue,
                        color: sunroofColor, palette: palette)
            SafetyBadge(icon: "car.rear", title: "尾门", value: stateValue(kindState(.trunk), closed: "已关", open: "未关"),
                        color: stateColor(kindState(.trunk)), palette: palette)
        }
    }

    private var quickActionsRow: some View {
        HStack(spacing: 6) {
            quickButton(title: "锁车", icon: "lock.fill", enabled: snapshot.isLocked != true, action: onLock)
            quickButton(title: "关车窗", icon: "arrow.up.to.line", enabled: kindState(.window) != .closed || kindState(.window) == .unknown, action: onCloseWindows)
            quickButton(title: "关天窗", icon: "sun.max", enabled: canCloseSunroof && sunroof != .closed, action: onCloseSunroof)
            quickButton(title: "关尾门", icon: "car.rear", enabled: canCloseTailgate, action: onTailgate)
        }
    }

    private func quickButton(title: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(palette.text.opacity(0.92))
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.panelStrong.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.stroke, lineWidth: 0.8))
        }
        .buttonStyle(StudioPressStyle())
        .disabled(!enabled || isBusy)
        .opacity(enabled ? 1 : 0.45)
    }

    private var theftRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(supportsTheftRemind ? palette.accent : palette.faint)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("防盗提醒")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.text)
                Text(theftSubtitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.faint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(get: { theftOn }, set: { onTheftToggle($0) }))
                .labelsHidden()
                .tint(palette.accent)
                .disabled(!supportsTheftRemind || isBusy)
                .opacity(supportsTheftRemind ? 1 : 0.4)
        }
    }
}

private struct SafetyBadge: View {
    let icon: String
    let title: String
    let value: String
    let color: Color
    let palette: HudPalette

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(height: 16)
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(palette.faint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.panelStrong.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(color.opacity(0.28), lineWidth: 0.8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) \(value)")
    }
}
