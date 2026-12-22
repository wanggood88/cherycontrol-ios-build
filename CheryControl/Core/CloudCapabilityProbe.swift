import Foundation
import CheryVehicleSDK

/// 云端能力探测结果状态。
public enum CloudProbeState: String, Sendable {
    /// 云端返回数据 / 权限清单已开通。
    case available
    /// 云端请求成功但返回空内容。
    case empty
    /// 云端权限清单未授权 / 未开通。
    case restricted
    /// 当前平台或通道不支持。
    case unsupported
    /// 请求失败（网络、业务码或会话问题）。
    case failed
    /// 无法从权限清单确认，需要以车辆回执为准。
    case unknown
}

/// 单个云端数据接口的探测结果。
public struct CloudDataProbe: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let title: String
    public let state: CloudProbeState
    public let detail: String
    public let rawText: String?

    public init(key: String, title: String, state: CloudProbeState, detail: String, rawText: String?) {
        self.key = key; self.title = title; self.state = state; self.detail = detail; self.rawText = rawText
    }
}

/// 单个云端控制项的能力判断。
public struct CloudControlCapability: Identifiable, Equatable, Sendable {
    public var id: String { action }
    public let action: String
    public let title: String
    public let icon: String
    public let state: CloudProbeState
    public let detail: String

    public init(action: String, title: String, icon: String, state: CloudProbeState, detail: String) {
        self.action = action; self.title = title; self.icon = icon; self.state = state; self.detail = detail
    }
}

/// 权限清单中的关键授权点。
public struct CloudPermissionPoint: Identifiable, Equatable, Sendable {
    public var id: String { title }
    public let title: String
    public let granted: Bool?

    public init(title: String, granted: Bool?) { self.title = title; self.granted = granted }
    public var text: String {
        if granted == true { return "已授权" }
        if granted == false { return "未授权" }
        return "未知"
    }
}

/// 一次云端能力探测的完整结果（只读，不会发送车辆控制）。
public struct CloudCapabilityReport: Equatable, Sendable {
    public let carName: String
    public let vinSuffix: String
    public let platformLabel: String
    public let powertrainLabel: String
    public let supportsRemoteControl: Bool
    public let generatedAt: Date
    public let permissionSource: String
    public let permissionCount: Int?
    public let permissionPoints: [CloudPermissionPoint]
    public let permissionNote: String
    public let controls: [CloudControlCapability]
    public let dataProbes: [CloudDataProbe]

    public var availableControls: [CloudControlCapability] { controls.filter { $0.state == .available } }
    public var unavailableControls: [CloudControlCapability] { controls.filter { $0.state != .available } }
    public var availableDataCount: Int { dataProbes.filter { $0.state == .available }.count }

    public init(carName: String, vinSuffix: String, platformLabel: String, powertrainLabel: String,
                supportsRemoteControl: Bool, generatedAt: Date, permissionSource: String, permissionCount: Int?,
                permissionPoints: [CloudPermissionPoint], permissionNote: String,
                controls: [CloudControlCapability], dataProbes: [CloudDataProbe]) {
        self.carName = carName; self.vinSuffix = vinSuffix; self.platformLabel = platformLabel
        self.powertrainLabel = powertrainLabel; self.supportsRemoteControl = supportsRemoteControl
        self.generatedAt = generatedAt; self.permissionSource = permissionSource
        self.permissionCount = permissionCount; self.permissionPoints = permissionPoints
        self.permissionNote = permissionNote; self.controls = controls; self.dataProbes = dataProbes
    }
}

/// AppModel 拉取单个数据接口后的结果。
public struct CloudDataFetch: Sendable {
    public var value: JSON?
    public var unsupported: Bool
    public var message: String?

    public init(value: JSON) { self.value = value; self.unsupported = false; self.message = nil }
    public init(unsupported: Bool) { self.value = nil; self.unsupported = unsupported; self.message = nil }
    public init(message: String) { self.value = nil; self.unsupported = false; self.message = message }
}

/// 把云端权限清单与实际拉取结果整理成页面可展示的能力报告。
public enum CloudCapabilityBuilder {
    public static func build(car: Vehicle, keys: [String], permissions: JSON?, permissionsError: String?,
                             fetches: [String: CloudDataFetch], now: Date = Date()) -> CloudCapabilityReport {
        let controlResult = controls(car: car, permissions: permissions)
        var probes: [CloudDataProbe] = []
        for key in keys where key != "state" && key != "permissions" {
            probes.append(dataProbe(key: key, fetch: fetches[key]))
        }
        let note: String
        if let permissionsError, permissions == nil {
            note = "权限清单读取失败：\(permissionsError)。控制项按平台能力列出，受限项可能显示为未确认。"
        } else if permissions == nil {
            note = controlResult.note
        } else {
            note = controlResult.note
        }
        return CloudCapabilityReport(
            carName: car.name,
            vinSuffix: car.shortVIN,
            platformLabel: car.platformLabel,
            powertrainLabel: car.powertrainLabel ?? car.powertrain,
            supportsRemoteControl: car.supportsRemoteControl,
            generatedAt: now,
            permissionSource: controlResult.source,
            permissionCount: controlResult.count,
            permissionPoints: controlResult.points,
            permissionNote: note,
            controls: controlResult.items,
            dataProbes: probes
        )
    }

    // MARK: - 控制能力

    private struct ControlResult {
        var items: [CloudControlCapability]
        var points: [CloudPermissionPoint]
        var source: String
        var count: Int?
        var note: String
    }

    private static func tri(_ value: Bool?) -> String {
        if value == true { return "已授权" }
        if value == false { return "未授权" }
        return "未知"
    }

    private static func gatedSummary(_ action: String, _ profile: VehiclePermissionProfile) -> String {
        switch action {
        case "sunroof": return "天窗权限：\(tri(profile.sunroof))"
        case "tailgate": return "尾门权限：打开 \(tri(profile.tailgateOpen)) / 关闭 \(tri(profile.tailgateClose))"
        default: return "权限清单已允许"
        }
    }

    private static func controls(car: Vehicle, permissions: JSON?) -> ControlResult {
        if car.isZhiyun { return zhiyunControls(car: car, permissions: permissions) }
        if car.isQQ { return qqControls(car: car) }
        if car.isSTSP { return stspControls(car: car, permissions: permissions) }
        return catalogControls(car: car, permissions: permissions)
    }

    /// NTSP / DTSP / 只读通道：按内置云端控制目录 + 权限清单（天窗/尾门/后备箱）。
    private static func catalogControls(car: Vehicle, permissions: JSON?) -> ControlResult {
        let definitions = ControlLibrary.definitions(for: car)
        let profile = permissions.map { VehiclePermissionProfile(body: $0, vehicle: car) }
        var items: [CloudControlCapability] = []
        for (action, definition) in definitions {
            let gated = action == "sunroof" || action == "tailgate" || action.hasPrefix("basic:tailgate")
            let platformAllowed = ControlLibrary.allows(action, vehicle: car)
            let state: CloudProbeState
            let detail: String
            if !platformAllowed {
                state = .restricted
                detail = "\(car.platformLabel) 未开放此控制"
            } else if gated {
                if let profile {
                    if profile.allows(action, vehicle: car) {
                        state = .available
                        detail = "\(car.platformLabel) 云端控制目录 · \(gatedSummary(action, profile))"
                    } else {
                        state = .restricted
                        detail = "权限清单未授权 · \(gatedSummary(action, profile))"
                    }
                } else {
                    state = .unknown
                    detail = "未读取到权限清单，无法确认是否已授权"
                }
            } else {
                state = .available
                detail = "\(car.platformLabel) 云端控制目录"
            }
            items.append(CloudControlCapability(action: action, title: definition.label,
                                                icon: ControlLibrary.icon(action), state: state, detail: detail))
        }
        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        var points: [CloudPermissionPoint] = []
        if let profile, permissions != nil {
            points = [
                CloudPermissionPoint(title: "天窗", granted: profile.sunroof),
                CloudPermissionPoint(title: "电动尾门打开", granted: profile.tailgateOpen),
                CloudPermissionPoint(title: "电动尾门关闭", granted: profile.tailgateClose),
                CloudPermissionPoint(title: "后备箱解锁", granted: profile.trunkUnlock),
            ]
        }
        let count: Int?
        if let array = permissions?.array { count = array.count } else { count = nil }
        let source = permissions == nil ? "\(car.platformLabel)（无权限清单）" : "\(car.platformLabel) 权限清单"
        let note: String
        if car.isNTSP {
            note = "云端控制目录 \(definitions.count) 项；天窗/尾门按权限清单逐项判断，其余控制没有逐项权限映射，以车辆回执为准。"
        } else if car.isDTSP {
            note = "DTSP 云端仅开放 \(definitions.count) 项控制；天窗/尾门按权限清单判断，其余以车辆回执为准。"
        } else {
            note = "当前平台没有可用的云端控制目录（只读通道或未知平台）。"
        }
        return ControlResult(items: items, points: points, source: source, count: count, note: note)
    }

    /// STSP：用权限清单里的 funs 功能码判断每项控制是否开通。
    private static func stspControls(car: Vehicle, permissions: JSON?) -> ControlResult {
        let controlsMap = VehicleCapabilities.stspControls(permissions ?? .null)["controls"].object ?? [:]
        let definitions = ControlLibrary.definitions(for: car)
        let funsArray = permissions?["funs"].array
        let funsValid = (funsArray?.isEmpty == false)
        var items: [CloudControlCapability] = []
        for (action, definition) in definitions {
            let platformAllowed = ControlLibrary.allows(action, vehicle: car)
            let key = STSPFeatureOptions.feature(action) ?? action
            let entry = controlsMap[key]
            let code = entry?["permission_code"].text ?? ""
            var listed: Bool?
            if case .bool(let value)? = entry?["service_listed"] { listed = value }
            let state: CloudProbeState
            let detail: String
            if !platformAllowed {
                state = .restricted
                detail = "STSP 平台未开放此控制"
            } else if permissions == nil {
                state = .unknown
                detail = "未读取到 STSP 权限清单"
            } else if !funsValid {
                state = .unknown
                detail = code.isEmpty ? "该特性没有对应功能码，无法从云端确认" : "权限清单为空或格式异常，无法确认（功能码 \(code)）"
            } else if let listed {
                if listed {
                    state = .available
                    detail = "STSP funs 已开通" + (code.isEmpty ? "" : "（功能码 \(code)）")
                } else {
                    state = .restricted
                    detail = code.isEmpty ? "STSP funs 未列出（该特性未映射到功能码）" : "STSP funs 未列出（功能码 \(code)）"
                }
            } else {
                state = .unknown
                detail = code.isEmpty ? "该特性没有对应功能码，无法从云端确认" : "权限清单未提供该功能码的状态（\(code)）"
            }
            items.append(CloudControlCapability(action: action, title: definition.label,
                                                icon: ControlLibrary.icon(action), state: state, detail: detail))
        }
        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        var points: [CloudPermissionPoint] = []
        if let funsArray, !funsArray.isEmpty {
            let codes = Set(funsArray.map { $0["cmdCode"].text }.filter { !$0.isEmpty })
            points = [
                CloudPermissionPoint(title: "车门锁（00623）", granted: codes.contains("00623")),
                CloudPermissionPoint(title: "车窗（00715）", granted: codes.contains("00715")),
                CloudPermissionPoint(title: "天窗（00714）", granted: codes.contains("00714")),
                CloudPermissionPoint(title: "尾门（00717）", granted: codes.contains("00717")),
                CloudPermissionPoint(title: "空调（1010）", granted: codes.contains("1010")),
                CloudPermissionPoint(title: "远程启动（00779）", granted: codes.contains("00779")),
            ]
        }
        let note = "STSP 以权限清单 funs 功能码判断是否开通；未列出仅表示权限清单未包含（可能受账号或配置限制），不代表硬件一定不存在。"
        return ControlResult(items: items, points: points,
                             source: "STSP funs 功能码", count: funsArray?.count, note: note)
    }

    /// 智云：基础控制 + 固定 6 项天窗/尾门/后备箱控制，按权限树节点判断。
    private static func zhiyunControls(car: Vehicle, permissions: JSON?) -> ControlResult {
        let profile = VehiclePermissionProfile(body: permissions ?? .null, vehicle: car)
        var items: [CloudControlCapability] = []
        for action in VehicleAction.allCases where ControlLibrary.allows("basic:" + action.rawValue, vehicle: car) {
            items.append(CloudControlCapability(action: "basic:" + action.rawValue, title: action.title,
                                                icon: action.icon, state: .available, detail: "智云云端基础控制"))
        }
        let extras: [(String, String)] = [
            ("zhiyun:sunroofOpen", "打开天窗"),
            ("zhiyun:sunroofVent", "天窗通风"),
            ("zhiyun:sunroofClose", "关闭天窗"),
            ("zhiyun:trunkUnlock", "后备箱解锁"),
            ("zhiyun:electricTailgateOpen", "打开电动尾门"),
            ("zhiyun:electricTailgateClose", "关闭电动尾门"),
        ]
        for (action, title) in extras {
            let state: CloudProbeState
            let detail: String
            if permissions == nil {
                state = .unknown
                detail = "未读取到智云权限树"
            } else if profile.allows(action, vehicle: car) {
                state = .available
                detail = "智云权限树对应节点已授权"
            } else {
                state = .restricted
                detail = "智云权限树未授权或缺少对应节点"
            }
            items.append(CloudControlCapability(action: action, title: title,
                                                icon: ControlLibrary.icon(action), state: state, detail: detail))
        }

        var points: [CloudPermissionPoint] = []
        if permissions != nil {
            points = [
                CloudPermissionPoint(title: "天窗", granted: profile.sunroof),
                CloudPermissionPoint(title: "电动尾门打开", granted: profile.tailgateOpen),
                CloudPermissionPoint(title: "电动尾门关闭", granted: profile.tailgateClose),
                CloudPermissionPoint(title: "后备箱解锁", granted: profile.trunkUnlock),
            ]
        }
        let count = permissions.flatMap { countNodes($0["authoriy"]["children"]) }
        let note = "智云仅开放基础控制与天窗/尾门/后备箱；权限树对应节点 state=1 视为授权，其余控制未在接口中提供。"
        return ControlResult(items: items, points: points,
                             source: permissions == nil ? "智云（无权限树）" : "智云权限树",
                             count: count, note: note)
    }

    private static func countNodes(_ value: JSON) -> Int? {
        guard let array = value.array else { return nil }
        return array.reduce(0) { $0 + 1 + (countNodes($1["children"]) ?? 0) }
    }

    /// QQ：基础控制 + 预约充电。
    private static func qqControls(car: Vehicle) -> ControlResult {
        var items: [CloudControlCapability] = []
        for action in VehicleAction.allCases where ControlLibrary.allows("basic:" + action.rawValue, vehicle: car) {
            items.append(CloudControlCapability(action: "basic:" + action.rawValue, title: action.title,
                                                icon: action.icon, state: .available, detail: "QQ 云端支持"))
        }
        items.append(CloudControlCapability(action: "qq:chargeSchedule", title: "预约充电",
                                            icon: "bolt.badge.clock.fill", state: .available, detail: "QQ 云端支持（独立页面）"))
        items.append(CloudControlCapability(action: ConfiguredControl.qqChargingPageAction, title: "预约充电页面",
                                            icon: "bolt.badge.clock.fill", state: .available, detail: "QQ 独立功能页"))
        let note = "QQ 云端提供基础控制与预约充电；充电信息可读取，未提供权限清单。"
        return ControlResult(items: items, points: [], source: "QQ 未提供权限清单", count: nil, note: note)
    }

    // MARK: - 数据接口

    private static func dataProbe(key: String, fetch: CloudDataFetch?) -> CloudDataProbe {
        let title = VehicleDataLibrary.titles[key] ?? key
        guard let fetch else {
            return CloudDataProbe(key: key, title: title, state: .unknown, detail: "未执行探测", rawText: nil)
        }
        if fetch.unsupported {
            return CloudDataProbe(key: key, title: title, state: .unsupported, detail: "当前平台不支持该数据接口", rawText: nil)
        }
        if let message = fetch.message {
            var detail = message
            if ["driveDay", "driveRecords"].contains(key) {
                detail += "（该接口可能需要日期或分页参数，可在「全部车控与自定义 → 数据与权限」填写）"
            }
            return CloudDataProbe(key: key, title: title, state: .failed, detail: detail, rawText: nil)
        }
        guard let value = fetch.value else {
            return CloudDataProbe(key: key, title: title, state: .unknown, detail: "云端未返回内容", rawText: nil)
        }
        let summary = summarize(value)
        let compact = (try? value.compact()) ?? ""
        let raw: String? = compact.isEmpty ? nil : (compact.count > 12000 ? String(compact.prefix(12000)) + "\n…（内容较长，已截断）" : compact)
        return CloudDataProbe(key: key, title: title,
                              state: summary.isEmpty ? .empty : .available,
                              detail: "拉取成功 · " + summary.text, rawText: raw)
    }

    private static func summarize(_ value: JSON) -> (isEmpty: Bool, text: String) {
        switch value {
        case .null:
            return (true, "返回 null")
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed.isEmpty, trimmed.isEmpty ? "空文本" : "文本 \(trimmed.count) 字")
        case .array(let items):
            return (items.isEmpty, items.isEmpty ? "空列表（0 条）" : "\(items.count) 条记录")
        case .object(let map):
            return (map.isEmpty, map.isEmpty ? "空对象" : "\(map.count) 个字段")
        case .number(let number):
            return (false, "数值 \(number)")
        case .bool(let flag):
            return (false, "布尔 \(flag)")
        }
    }
}
