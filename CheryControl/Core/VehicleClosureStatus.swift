import Foundation
import CheryVehicleSDK

/// 天窗开闭状态。
/// 云端车况同时可能返回 `sunroofState`（当前位置状态）与 `sunroofOperateState`（操作状态），
/// 两者编码完全不同（取自官方 App / 哈基瑞反编译 `bt3.i`）：
/// - `sunroofOperateState`：`1`=已翘起、`2`=已关闭、`6`/`7`=已完全开启
/// - `sunroofState`：`1`=已关闭、`9`/`11`=已完全开启、`12`=已翘起
/// 车辆实际关闭时通常上报 operate=2、state=1，两者都表示已关闭。
public enum SunroofReading: Equatable, Sendable {
    case closed
    case open
    case tilted
    case unknown

    public var isOpen: Bool { self == .open || self == .tilted }

    public var label: String {
        switch self {
        case .closed: return "已关闭"
        case .open: return "已完全开启"
        case .tilted: return "已翘起"
        case .unknown: return "状态待确认"
        }
    }

    /// 解析诊断：两字段分别按各自编码解析；同时存在且结论不一致时，以位置状态
    /// `sunroofState`（车辆当前实际位置）为准，并在 `conflict` 中标记便于排查。
    public struct ParseResult: Equatable, Sendable {
        public let reading: SunroofReading
        public let conflict: Bool
        public let operateRaw: String
        public let stateRaw: String
    }

    public static func from(_ json: JSON) -> SunroofReading { parse(json).reading }

    public static func parse(_ json: JSON) -> ParseResult {
        let operateRaw = json["sunroofOperateState"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        let stateRaw = json["sunroofState"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fromOperate = decodeOperate(operateRaw)
        let fromState = decodeState(stateRaw)
        switch (fromOperate, fromState) {
        case let (a?, b?):
            return ParseResult(reading: b, conflict: a != b, operateRaw: operateRaw, stateRaw: stateRaw)
        case let (nil, b?):
            return ParseResult(reading: b, conflict: false, operateRaw: operateRaw, stateRaw: stateRaw)
        case let (a?, nil):
            return ParseResult(reading: a, conflict: false, operateRaw: operateRaw, stateRaw: stateRaw)
        default:
            return ParseResult(reading: .unknown, conflict: false, operateRaw: operateRaw, stateRaw: stateRaw)
        }
    }

    /// `sunroofOperateState` 操作状态：1=翘起、2=关闭、6/7=全开。
    private static func decodeOperate(_ raw: String) -> SunroofReading? {
        switch normalize(raw) {
        case "1": return .tilted
        case "2": return .closed
        case "6", "7": return .open
        default: return nil
        }
    }

    /// `sunroofState` 位置状态：1=关闭、9/11=全开、12=翘起。
    private static func decodeState(_ raw: String) -> SunroofReading? {
        switch normalize(raw) {
        case "1": return .closed
        case "9", "11": return .open
        case "12": return .tilted
        default: return nil
        }
    }

    /// 兼容 JSON 数字被编码成 "1.0" 之类的形式。
    private static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let dot = text.firstIndex(of: ".") {
            let fraction = text[text.index(after: dot)...]
            if !fraction.isEmpty, fraction.allSatisfy({ $0 == "0" }) {
                text = String(text[..<dot])
            }
        }
        return text
    }
}

public struct VehicleClosureReading: Equatable, Sendable, Identifiable {
    public enum State: String, Sendable { case closed, notClosed, unknown }
    public enum Kind: String, Sendable { case window, door, trunk, sunroof }
    public let id: String
    public let title: String
    public let kind: Kind
    public let state: State
    public var label: String {
        switch state { case .closed: return "已关闭"; case .notClosed: return "未关闭"; case .unknown: return "状态待确认" }
    }
    static func textState(_ value: JSON, cheryContact: Bool) -> State? {
        switch value {
        case .bool(let open): return open ? .notClosed : .closed
        case .null: return nil
        default: break
        }
        let raw = value.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw.isEmpty { return nil }
        // Chery door contact fields are distinct from window telemetry (1/2),
        // doorLock, trunkLock, and liftgateOperateState. Never decode command state here.
        if cheryContact {
            if raw == "0" { return .closed }
            if raw == "1" { return .notClosed }
        }
        switch raw {
        case "closed", "close", "已关闭", "关闭": return .closed
        case "open", "opened", "未关闭", "已打开", "打开", "ajar": return .notClosed
        default: return .unknown
        }
    }
    public static func from(_ json: JSON, chery: Bool = true) -> [Self] {
        var readings = VehicleWindowReading.Position.allCases.map { position -> Self in
            let state: State
            if chery {
                let raw = json[position.rawValue + "WindowState"].text
                switch VehicleWindowReading.parse(raw) {
                case .closed: state = .closed
                case .notClosed, .open, .vent: state = .notClosed
                case .unknown: state = .unknown
                }
            } else {
                let value = json[position.rawValue + "WindowState"]
                state = value.text == "2" ? .closed : (textState(value, cheryContact: false) ?? .unknown)
            }
            return Self(id: position.rawValue + "Window", title: position.title + "车窗", kind: .window, state: state)
        }
        // The aggregate field is only a fallback when no per-window field was returned.
        if chery && VehicleWindowReading.readings(json).isEmpty {
            let raw = json["windowStatus"].text
            let combined: State = raw == "0" ? .closed : ["1", "2"].contains(raw) ? .notClosed : .unknown
            readings = readings.map { Self(id: $0.id, title: $0.title, kind: .window, state: combined) }
        }
        for position in VehicleWindowReading.Position.allCases {
            readings.append(Self(id: position.rawValue + "Door", title: position.title + "车门", kind: .door,
                                 state: !chery && json[position.rawValue + "Door"].text == "0" ? .closed : (textState(json[position.rawValue + "Door"], cheryContact: chery) ?? .unknown)))
        }
        let trunk: State? = !chery && json["trunkDoor"].text == "0" ? .closed : textState(json["trunkDoor"], cheryContact: chery)
        // Other manufacturers' liftgateState numeric enumerations are not verified;
        // unambiguous textual feedback can be used, but 0xFF/255/missing stays unknown.
        let liftgate = textState(json["liftgateState"], cheryContact: false)
        let explicit = [trunk, liftgate].compactMap { $0 }.filter { $0 != .unknown }
        let state = Set(explicit.map(\.rawValue)).count > 1 ? State.unknown : (explicit.first ?? .unknown)
        readings.append(Self(id: "trunk", title: "尾箱", kind: .trunk, state: state))
        return readings
    }
}

public struct VehicleClosureStatus: Equatable, Sendable {
    public let readings: [VehicleClosureReading]
    public var hasUnclosed: Bool { readings.contains { $0.state == .notClosed } }
    public var hasUnknown: Bool { readings.isEmpty || readings.contains { $0.state == .unknown } }
    public var title: String {
        let kinds = Set(readings.filter { $0.state == .notClosed }.map { $0.kind.rawValue })
        if kinds == [VehicleClosureReading.Kind.sunroof.rawValue] { return "天窗未关" }
        if kinds == [VehicleClosureReading.Kind.window.rawValue] { return "车窗未关" }
        if kinds == [VehicleClosureReading.Kind.trunk.rawValue] { return "尾箱未关" }
        if kinds == [VehicleClosureReading.Kind.door.rawValue] { return "车门未关" }
        if !kinds.isEmpty { return "门窗未关" }
        let unknownKinds = Set(readings.filter { $0.state == .unknown }.map { $0.kind.rawValue })
        if unknownKinds == [VehicleClosureReading.Kind.window.rawValue] { return "车窗状态待确认" }
        if unknownKinds == [VehicleClosureReading.Kind.door.rawValue] { return "车门状态待确认" }
        if unknownKinds == [VehicleClosureReading.Kind.trunk.rawValue] { return "尾箱状态待确认" }
        if unknownKinds == [VehicleClosureReading.Kind.sunroof.rawValue] { return "天窗状态待确认" }
        return hasUnknown ? "门窗状态待确认" : "门窗已关"
    }
    public init(snapshot: VehicleSnapshot) {
        var list: [VehicleClosureReading]
        if !snapshot.closureReadings.isEmpty {
            list = snapshot.closureReadings
        } else {
            let windows = snapshot.windowState
            let state: VehicleClosureReading.State = windows == "已关闭" ? .closed : ["已打开", "未关闭", "部分开启", "通风中"].contains(windows ?? "") ? .notClosed : .unknown
            list = [
                .init(id: "windows", title: "车窗", kind: .window, state: state),
                .init(id: "doors", title: "车门", kind: .door, state: .unknown),
                .init(id: "trunk", title: "尾箱", kind: .trunk, state: .unknown)
            ]
        }
        if !list.contains(where: { $0.kind == .sunroof }), snapshot.sunroof != .unknown {
            list.append(.init(id: "sunroof", title: "天窗", kind: .sunroof,
                              state: snapshot.sunroof.isOpen ? .notClosed : .closed))
        }
        readings = list
    }
}
